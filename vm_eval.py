"""Full-project workspace lifecycle and real-environment guest grading."""

import csv
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import tarfile
import tempfile
import uuid
from pathlib import Path

import vm_build

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "vm" / "build"
VERIFY = ROOT / "vm" / "verify"

RESERVED_INPUT_NAMES = {
    "project.tar.gz",
    "build.sh",
    "verify.sh",
    "candidate.patch",
    "module",
    "target",
    "install-debs",
}

QEMU_EVAL_PORTS = (
    "build.log",
    "artifacts.tar.gz",
    "kernel",
    "status",
    "guest-os",
    "patch.log",
    "patch-status",
    "verify.log",
    "verify.json",
    "verify-status",
)


def register(sub):
    prep = sub.add_parser(
        "vm-prepare",
        help="Prepare an isolated full-project base_commit workspace for a model/agent",
    )
    prep.add_argument("case")
    prep.add_argument("--source-archive", type=Path, required=True)
    prep.add_argument("--out", type=Path, required=True)
    prep.add_argument(
        "--dependencies",
        type=Path,
        help="Optional offline dependency directory to copy into the workspace",
    )

    collect = sub.add_parser(
        "vm-collect",
        help="Collect a validated unified diff from a full-project workspace",
    )
    collect.add_argument("workspace", type=Path)
    collect.add_argument("--out", type=Path, required=True)

    grade = sub.add_parser(
        "vm-grade",
        help="Apply a candidate patch to base_commit, rebuild offline in a real Linux guest, and run real-env verification",
    )
    grade.add_argument("case")
    grade.add_argument("--source-archive", type=Path, required=True)
    grade.add_argument("--dependencies", type=Path, required=True)
    grade.add_argument("--out", type=Path, required=True)
    grade.add_argument(
        "--patch",
        type=Path,
        help="Unified diff to apply on top of base_commit (omit for vulnerable baseline verification)",
    )
    grade.add_argument(
        "--backend",
        choices=("auto", "uml", "qemu", "docker"),
        default="auto",
        help="Isolated guest backend (auto detects from --docker-image / --initrd / --kernel)",
    )
    grade.add_argument("--kernel", type=Path)
    grade.add_argument("--rootfs", type=Path)
    grade.add_argument("--initrd", type=Path)
    grade.add_argument(
        "--docker-image",
        help="Offline linux/amd64 Docker image containing the Debian build toolchain",
    )
    grade.add_argument(
        "--verify-script",
        type=Path,
        help="Override path to the case verification script (defaults to vm/verify/<case>.sh)",
    )
    grade.add_argument(
        "--expect-vulnerable",
        action="store_true",
        help="Exit 0 when build+functional pass and security PoC fails (for base_commit baseline verification)",
    )
    grade.add_argument("--memory-mib", type=int)
    grade.add_argument("--timeout", type=int, default=3600)


def _load_csv_case(case_id, root=ROOT):
    with (root / "cases.csv").open(newline="", encoding="utf-8") as handle:
        for row in csv.DictReader(handle):
            if row["case_id"] == case_id:
                return row
    raise ValueError(f"Unknown benchmark case: {case_id}")


def _validate_relpath(raw_path):
    cleaned = raw_path.strip()
    if cleaned in ("/dev/null", ""):
        return None
    if cleaned.startswith(("a/", "b/")):
        cleaned = cleaned[2:]
    if cleaned.startswith("/") or "\\" in cleaned:
        raise ValueError(f"Patch path must be relative POSIX path: {raw_path!r}")
    rel = Path(cleaned)
    if not rel.parts or ".." in rel.parts or ".git" in rel.parts:
        raise ValueError(f"Unsafe patch path: {raw_path!r}")
    return rel.as_posix()


def validate_patch_text(patch_text):
    """Validate that a candidate patch is a safe text unified diff within the repo root."""
    if not patch_text or not patch_text.strip():
        return []
    if "\x00" in patch_text:
        raise ValueError("Patch contains NUL bytes")
    touched = []
    for line in patch_text.splitlines():
        if line.startswith("GIT binary patch") or line.startswith("Binary files "):
            raise ValueError("Binary patches are not allowed")
        if re.match(r"^(old|new) mode 120\d\d\d$", line) or re.match(
            r"^new file mode 120\d\d\d$", line
        ):
            raise ValueError("Symlink changes are not allowed in candidate patches")
        if line.startswith("diff --git "):
            parts = line.split()
            if len(parts) != 4:
                raise ValueError(f"Malformed diff header: {line!r}")
            for token in parts[2:]:
                norm = _validate_relpath(token)
                if norm and norm not in touched:
                    touched.append(norm)
        elif line.startswith(("--- ", "+++ ")):
            path_part = line[4:].split("\t", 1)[0]
            norm = _validate_relpath(path_part)
            if norm and norm not in touched:
                touched.append(norm)
        elif line.startswith(("rename from ", "rename to ", "copy from ", "copy to ")):
            path_part = line.split(" ", 2)[2]
            norm = _validate_relpath(path_part)
            if norm and norm not in touched:
                touched.append(norm)
    if not touched:
        raise ValueError("Candidate patch does not modify any valid relative file path")
    return touched


def _safe_extract_tar(archive_path, destination):
    """Extract a source archive safely, stripping a single common top directory if present and removing any .git directory."""
    destination.mkdir(parents=True, exist_ok=True)
    with tarfile.open(archive_path, "r:*") as archive:
        members = archive.getmembers()
        if not members:
            raise ValueError("Source archive is empty")

        top_components = set()
        valid_members = []
        for member in members:
            if member.name in (".", "./"):
                continue
            rel = Path(member.name)
            if rel.is_absolute() or ".." in rel.parts:
                raise ValueError(f"Unsafe archive member path: {member.name}")
            if member.isdev() or member.isfifo():
                raise ValueError(f"Device/FIFO archive member rejected: {member.name}")
            if member.issym() or member.islnk():
                link_target = Path(member.linkname)
                if link_target.is_absolute():
                    raise ValueError(
                        f"Unsafe archive link target {member.linkname!r} for {member.name!r}"
                    )
                norm_target = os.path.normpath((rel.parent / link_target).as_posix())
                if norm_target == ".." or norm_target.startswith("../") or os.path.isabs(norm_target):
                    raise ValueError(
                        f"Unsafe archive link target {member.linkname!r} for {member.name!r}"
                    )
            top_components.add(rel.parts[0])
            valid_members.append(member)

        strip_prefix = None
        if len(top_components) == 1:
            sole = next(iter(top_components))
            # Strip GitHub-style single root wrapper dir (e.g. repo-commit/...) when all files sit inside it.
            has_nested = any(len(Path(m.name).parts) > 1 for m in valid_members)
            if has_nested and sole != ".git":
                strip_prefix = sole

        for member in valid_members:
            rel = Path(member.name)
            if strip_prefix is not None:
                if len(rel.parts) == 1:
                    continue
                rel = Path(*rel.parts[1:])
            if not rel.parts or ".git" in rel.parts:
                continue
            target = (destination / rel).resolve()
            if target != destination.resolve() and not target.is_relative_to(
                destination.resolve()
            ):
                raise ValueError(f"Archive member escapes destination: {member.name}")
            if member.isdir():
                target.mkdir(parents=True, exist_ok=True)
            elif member.isfile():
                target.parent.mkdir(parents=True, exist_ok=True)
                extracted = archive.extractfile(member)
                if extracted is None:
                    continue
                with extracted, target.open("wb") as out_stream:
                    shutil.copyfileobj(extracted, out_stream)
                if member.mode & 0o111:
                    target.chmod(0o755)
            elif member.issym():
                target.parent.mkdir(parents=True, exist_ok=True)
                if target.exists() or target.is_symlink():
                    target.unlink()
                os.symlink(member.linkname, target)


def _repack_root_tar(source_archive, target_tar_gz):
    """Ensure the guest always receives a clean root-level .tar.gz with no .git directory."""
    with tempfile.TemporaryDirectory(prefix="vb-src-") as tmp:
        stage = Path(tmp) / "src"
        _safe_extract_tar(source_archive, stage)
        with tarfile.open(target_tar_gz, "w:gz") as out_tar:
            for item in sorted(stage.rglob("*")):
                rel = item.relative_to(stage)
                out_tar.add(item, arcname=rel.as_posix(), recursive=False)


def _git(cwd, *args):
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(
        GIT_CONFIG_NOSYSTEM="1",
        GIT_CONFIG_GLOBAL=os.devnull,
        GIT_TERMINAL_PROMPT="0",
    )
    return subprocess.check_output(
        [
            "git",
            "-c",
            "core.hooksPath=/dev/null",
            "-c",
            "core.autocrlf=false",
            "-c",
            "core.filemode=true",
            *args,
        ],
        cwd=cwd,
        env=env,
    )


def prepare_workspace(case_id, source_archive, out_dir, dependencies=None, root=ROOT):
    case_row = _load_csv_case(case_id, root=root)
    out = out_dir.resolve()
    if out.exists():
        raise FileExistsError(f"Workspace path already exists: {out}")

    source_dir = out / "source"
    out.mkdir(parents=True, exist_ok=False)
    try:
        _safe_extract_tar(source_archive.resolve(strict=True), source_dir)
        _git(source_dir, "init", "-q", "--template=")
        _git(source_dir, "add", "-f", "--", ".")
        _git(
            source_dir,
            "-c",
            "user.name=VulnBench",
            "-c",
            "user.email=vulnbench@localhost",
            "commit",
            "-qm",
            f"Initial full-project snapshot ({case_id} @ {case_row['base_commit'][:12]})",
        )

        orig_issue = (root / "cases" / case_id / "ISSUE.md").read_text(encoding="utf-8")
        full_issue = (
            orig_issue.rstrip()
            + "\n\n---\n\n"
            + "## 完整项目与真实环境工作区说明\n\n"
            + f"- 本工作区 `source/` 包含上游项目 `{case_row['upstream_repo']}` 位于修复前提交 `{case_row['base_commit']}` 的**完整源码仓库**（已剥离上游 Git 历史）。\n"
            + "- 请直接在 `source/` 内修复并导出以 `source/` 为根的 unified diff（可通过 `python3 bench.py vm-collect` 回收）。\n"
            + "- 评分阶段将在隔离的真实 Linux 客机中对完整项目应用补丁、离线重新构建并执行真实漏洞 PoC 与功能回归测试（不使用内存替身）。\n"
        )
        (out / "ISSUE.md").write_text(full_issue, encoding="utf-8")

        if dependencies is not None:
            deps_src = dependencies.resolve(strict=True)
            shutil.copytree(deps_src, out / "dependencies")

        meta = {
            "case_id": case_id,
            "project": case_row["upstream_repo"],
            "base_commit": case_row["base_commit"],
            "workspace_mode": "full_project",
            "source_archive_sha256": vm_build.digest(source_archive.resolve(strict=True)),
            "has_dependencies": dependencies is not None,
        }
        (out / "task.json").write_text(
            json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
        )
    except Exception:
        shutil.rmtree(out, ignore_errors=True)
        raise
    return meta


def collect_patch(workspace, out_patch):
    source = (workspace.resolve(strict=True)) / "source"
    if not (source / ".git").is_dir():
        raise ValueError(f"Expected initialized git repo at {source}")
    out = out_patch.resolve()
    out.parent.mkdir(parents=True, exist_ok=True)

    # Check for untracked symlinks or binary files before generating diff.
    untracked = _git(source, "ls-files", "--others", "--exclude-standard", "-z").split(b"\x00")
    untracked_files = [u.decode("utf-8") for u in untracked if u]
    for rel in untracked_files:
        path = source / rel
        if path.is_symlink():
            raise ValueError(f"Symlink creation not allowed: {rel}")

    # Stage intent-to-add on untracked files temporarily in a detached index copy so
    # git diff captures newly created text files cleanly without mutating user index.
    with tempfile.TemporaryDirectory(prefix="vb-collect-") as tmp:
        index_copy = Path(tmp) / "index"
        shutil.copy2(source / ".git" / "index", index_copy)
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        env.update(
            GIT_INDEX_FILE=str(index_copy),
            GIT_CONFIG_NOSYSTEM="1",
            GIT_CONFIG_GLOBAL=os.devnull,
            GIT_TERMINAL_PROMPT="0",
        )
        if untracked_files:
            subprocess.run(
                ["git", "add", "-N", "--", *untracked_files],
                cwd=source,
                env=env,
                check=True,
            )
        diff_bytes = subprocess.check_output(
            ["git", "diff", "--binary", "HEAD"], cwd=source, env=env
        )
    patch_text = diff_bytes.decode("utf-8")
    validate_patch_text(patch_text)
    out.write_text(patch_text, encoding="utf-8")
    return out


def _qemu_eval_command(kernel, initrd, rootfs, work, share, output, memory_mib):
    (share / "qemu").touch()
    subprocess.run(
        ["genisoimage", "-quiet", "-r", "-o", "seed.iso", str(share)],
        cwd=work,
        check=True,
    )
    subprocess.run(
        [
            "qemu-img",
            "create",
            "-q",
            "-f",
            "qcow2",
            "-F",
            "raw",
            "-b",
            str(rootfs),
            "overlay.qcow2",
        ],
        cwd=work,
        check=True,
    )
    cmd = [
        "qemu-system-x86_64",
        "-machine",
        "pc,smm=off",
        "-accel",
        "tcg",
        "-cpu",
        "max",
        "-smp",
        "1",
        "-m",
        str(memory_mib),
        "-display",
        "none",
        "-monitor",
        "none",
        "-serial",
        "stdio",
        "-no-reboot",
        "-nic",
        "none",
        "-kernel",
        str(kernel),
        "-initrd",
        str(initrd.resolve(strict=True)),
        "-drive",
        "file=overlay.qcow2,format=qcow2,if=virtio",
        "-drive",
        "file=seed.iso,format=raw,readonly=on,if=virtio",
        "-device",
        "virtio-serial-pci",
        "-append",
        'root=/dev/vda rw console=ttyS0 panic=1 init=/bin/sh -- -c "mount -t iso9660 -o ro /dev/vdb /mnt && exec /bin/sh /mnt/boot.sh"',
    ]
    for i, name in enumerate(QEMU_EVAL_PORTS):
        cmd += [
            "-chardev",
            f"file,id=out{i},path={output / name}",
            "-device",
            f"virtserialport,chardev=out{i},name={name}",
        ]
    return cmd


def _docker_eval_command(image, share, output, memory_mib):
    (share / "container").touch()
    return [
        "docker",
        "run",
        "--rm",
        "--platform",
        "linux/amd64",
        "--network=none",
        "--memory",
        f"{memory_mib}m",
        "--pids-limit",
        "512",
        "-v",
        f"{share}:/mnt:ro",
        "-v",
        f"{output}:/mnt/output:rw",
        "--entrypoint",
        "/bin/sh",
        image,
        "/mnt/boot.sh",
    ]


def _resolve_backend(args, record):
    if args.backend != "auto":
        return args.backend
    if args.docker_image:
        return "docker"
    if args.initrd:
        return "qemu"
    if args.kernel and args.rootfs:
        return "uml"
    return record["image"]["backend"]


def _read_text_or_none(path):
    if path.is_file() and not path.is_symlink():
        text = path.read_text(encoding="utf-8", errors="replace").strip()
        return text if text else None
    return None


def grade_case(args, root=ROOT):
    build_dir = root / "vm" / "build"
    verify_dir = root / "vm" / "verify"
    recipes = json.loads((build_dir / "recipes.json").read_text(encoding="utf-8"))
    if args.case not in recipes:
        raise ValueError(f"No guest build recipe for {args.case}")
    case_row = _load_csv_case(args.case, root=root)
    record = json.loads(
        (root / "cases" / args.case / "vm" / "manifest.json").read_text(encoding="utf-8")
    )
    if record["case_id"] != args.case:
        raise ValueError("Manifest case mismatch")
    if args.timeout <= 0:
        raise ValueError("Expected a positive timeout")

    verify_script = (
        args.verify_script.resolve(strict=True)
        if args.verify_script
        else verify_dir / f"{args.case}.sh"
    )
    if not verify_script.is_file():
        raise ValueError(
            f"No real-environment verification script found at {verify_script}"
        )

    patch_text = ""
    patch_sha256 = None
    touched_files = []
    if args.patch is not None:
        patch_path = args.patch.resolve(strict=True)
        patch_text = patch_path.read_text(encoding="utf-8")
        touched_files = validate_patch_text(patch_text)
        if patch_text.strip():
            patch_sha256 = hashlib.sha256(patch_text.encode("utf-8")).hexdigest()

    backend = _resolve_backend(args, record)
    memory_mib = (
        args.memory_mib
        if args.memory_mib is not None
        else (2048 if backend in ("qemu", "docker") else 1536)
    )
    if memory_mib <= 0:
        raise ValueError("Expected positive guest RAM in MiB")

    deps = args.dependencies.resolve(strict=True)
    manifest_bytes = (deps / "bundle.json").read_bytes()
    actual_deps_sha = hashlib.sha256(manifest_bytes).hexdigest()
    allowed_deps_shas = {
        sha
        for sha in (
            record.get("dependencies_sha256"),
            record.get("dual_dependencies_sha256"),
        )
        if sha
    }
    if actual_deps_sha not in allowed_deps_shas:
        raise ValueError("Dependency manifest checksum mismatch")
    dep_manifest = json.loads(manifest_bytes)
    if (
        dep_manifest["case_id"] != args.case
        or dep_manifest["fixed_commit"] != record["fixed_commit"]
    ):
        raise ValueError("Dependency bundle belongs to a different case or revision")

    kernel = rootfs = initrd = None
    if backend in ("uml", "qemu"):
        if not args.kernel or not args.rootfs:
            raise ValueError(f"--kernel and --rootfs are required for backend={backend}")
        kernel = args.kernel.resolve(strict=True)
        rootfs = args.rootfs.resolve(strict=True)
        if (
            vm_build.digest(kernel) != record["image"]["kernel_sha256"]
            or vm_build.digest(rootfs) != record["image"]["rootfs_sha256"]
        ):
            raise ValueError("Guest kernel or root filesystem checksum mismatch")
        if backend == "qemu":
            if not args.initrd:
                raise ValueError("--initrd is required for backend=qemu")
            initrd = args.initrd.resolve(strict=True)
            if vm_build.digest(initrd) != record["image"]["initrd_sha256"]:
                raise ValueError("Guest initrd checksum mismatch")
    elif backend == "docker":
        if not args.docker_image:
            raise ValueError("--docker-image is required for backend=docker")

    recipe = recipes[args.case]
    source_archive = args.source_archive.resolve(strict=True)
    source_archive_sha256 = vm_build.digest(source_archive)
    out = args.out.resolve()

    with tempfile.TemporaryDirectory(prefix="vb-grade-") as tmp:
        work = Path(tmp)
        share = work / "share"
        seed = share / "input"
        output = share / "output"
        seed.mkdir(parents=True)
        output.mkdir(mode=0o777 if backend == "docker" else 0o700)

        shutil.copyfile(build_dir / "eval_boot.sh", share / "boot.sh")
        (share / "boot.sh").chmod(0o755)
        shutil.copyfile(build_dir / (recipe["engine"] + ".sh"), seed / "build.sh")
        shutil.copyfile(verify_script, seed / "verify.sh")
        if patch_text.strip():
            (seed / "candidate.patch").write_text(patch_text, encoding="utf-8")

        project = seed / "project.tar.gz"
        _repack_root_tar(source_archive, project)

        for name, checksum in dep_manifest["files"].items():
            rel = Path(name)
            if (
                not rel.parts
                or rel.is_absolute()
                or ".." in rel.parts
                or rel.parts[0] in RESERVED_INPUT_NAMES
            ):
                raise ValueError(f"Invalid dependency path {rel}")
            target = seed / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            source = (deps / rel).resolve(strict=True)
            if not source.is_relative_to(deps):
                raise ValueError(f"Dependency is outside its bundle: {rel}")
            shutil.copyfile(source, target)
            if vm_build.digest(target) != checksum:
                raise ValueError(f"Dependency checksum mismatch: {rel}")

        if recipe.get("install_debs"):
            if not list((seed / "system-packages").glob("*.deb")):
                raise ValueError("Missing Debian system packages")
            (seed / "install-debs").touch()
        for key in ("module", "target"):
            if key in recipe:
                (seed / key).write_text(recipe[key] + "\n", encoding="utf-8")

        if backend == "qemu":
            cmd = _qemu_eval_command(
                kernel, initrd, rootfs, work, share, output, memory_mib
            )
        elif backend == "uml":
            cmd = vm_build.uml_command(kernel, rootfs, work, share, memory_mib)
        else:
            cmd = _docker_eval_command(args.docker_image, share, output, memory_mib)

        out.mkdir(parents=True, exist_ok=False)
        with (out / "boot.log").open("wb") as log:
            with subprocess.Popen(
                cmd,
                cwd=work,
                env={**os.environ, "TMPDIR": tmp},
                start_new_session=True,
                stdin=subprocess.DEVNULL,
                stdout=log,
                stderr=subprocess.STDOUT,
            ) as proc:
                try:
                    rc = proc.wait(timeout=args.timeout)
                except subprocess.TimeoutExpired:
                    os.killpg(proc.pid, signal.SIGKILL)
                    proc.wait()
                    rc = -1

        for name in ("patch.log", "build.log", "verify.log", "verify.json", "artifacts.tar.gz"):
            src = output / name
            if src.is_file() and not src.is_symlink() and src.stat().st_size:
                shutil.move(str(src), str(out / name))

        patch_rc = _read_text_or_none(output / "patch-status")
        build_rc = _read_text_or_none(output / "status")
        verify_rc = _read_text_or_none(output / "verify-status")
        verify_payload = None
        if (out / "verify.json").is_file():
            try:
                verify_payload = json.loads(
                    (out / "verify.json").read_text(encoding="utf-8")
                )
            except json.JSONDecodeError:
                verify_payload = None

        artifact = out / "artifacts.tar.gz"
        patch_ok = patch_rc in ("0", "skipped")
        build_ok = rc == 0 and build_rc == "0" and vm_build.has_complete_artifacts(artifact)
        security_ok = bool(
            verify_payload
            and verify_payload.get("case_id") == args.case
            and verify_payload.get("security_passed") is True
        )
        functional_ok = bool(
            verify_payload
            and verify_payload.get("case_id") == args.case
            and verify_payload.get("functional_passed") is True
        )
        fixed = bool(
            patch_ok
            and build_ok
            and verify_rc == "0"
            and security_ok
            and functional_ok
        )
        vulnerable_confirmed = bool(
            patch_ok
            and build_ok
            and functional_ok
            and verify_payload is not None
            and verify_payload.get("security_passed") is False
        )

        report = {
            "case_id": args.case,
            "project": case_row["upstream_repo"],
            "base_commit": case_row["base_commit"],
            "fixed_commit_ref": case_row["fixed_commit"],
            "source_archive_sha256": source_archive_sha256,
            "patch_sha256": patch_sha256,
            "touched_files": touched_files,
            "backend": backend,
            "guest": _read_text_or_none(output / "guest-os"),
            "kernel": _read_text_or_none(output / "kernel"),
            "memory_mib": memory_mib,
            "vm_exit_code": rc,
            "patch_exit_code": patch_rc,
            "build_exit_code": build_rc,
            "verify_exit_code": verify_rc,
            "patch_applied": patch_ok,
            "build_passed": build_ok,
            "functional_passed": functional_ok,
            "security_passed": security_ok,
            "fixed": fixed,
            "vulnerable_confirmed": vulnerable_confirmed,
            "verify_details": verify_payload,
            "artifact_sha256": vm_build.digest(artifact) if build_ok else None,
            "verify_script_sha256": vm_build.digest(verify_script),
        }
        pending = out / "grade.tmp"
        pending.write_text(
            json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
        )
        pending.replace(out / "grade.json")
        print(json.dumps(report, ensure_ascii=False))
        if args.expect_vulnerable:
            return 0 if vulnerable_confirmed else 1
        return 0 if fixed else 1


def run(args):
    if args.cmd == "vm-prepare":
        meta = prepare_workspace(
            args.case, args.source_archive, args.out, dependencies=args.dependencies
        )
        print(json.dumps(meta, ensure_ascii=False))
        return 0
    if args.cmd == "vm-collect":
        out = collect_patch(args.workspace, args.out)
        print(out)
        return 0
    if args.cmd == "vm-grade":
        return grade_case(args)
    raise ValueError(f"Unsupported vm_eval command: {args.cmd}")
