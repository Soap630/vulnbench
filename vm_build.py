"""Build a pinned full-project source archive in a fresh local Linux guest."""

import gzip
import hashlib
import json
import os
import shutil
import signal
import subprocess
import tarfile
import tempfile
import uuid
import zlib
from pathlib import Path


ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "vm" / "build"


def register(sub):
    parser = sub.add_parser("vm-build", help=__doc__)
    parser.add_argument("case")
    for name in ("kernel", "rootfs", "source-archive", "dependencies", "out"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument(
        "--initrd",
        type=Path,
        help="Boot the supplied Linux kernel and initrd under QEMU",
    )
    parser.add_argument("--memory-mib", type=int, help="Guest RAM in MiB")
    parser.add_argument("--timeout", type=int, default=3600)


def digest(path):
    with path.open("rb") as f:
        if hasattr(hashlib, "file_digest"):
            return hashlib.file_digest(f, "sha256").hexdigest()
        h = hashlib.sha256()
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
        return h.hexdigest()


def has_complete_artifacts(path):
    if not path.is_file():
        return False
    try:
        with gzip.open(path, "rb") as stream:
            with tarfile.open(fileobj=stream, mode="r|") as archive:
                files = sum(member.isfile() and member.size > 0 for member in archive)
            # Validate the gzip trailer even when tar has already reached its end marker.
            while stream.read(1024 * 1024):
                pass
        return files > 0
    except (EOFError, OSError, tarfile.TarError, zlib.error):
        return False


def uml_command(kernel, rootfs, work, share, memory_mib):
    vm_id = uuid.uuid4().hex[:12]
    return [
        str(kernel),
        "umid=" + vm_id,
        f"uml_dir={work}/uml",
        f"hostfs={share}",
        f"ubd0={work}/overlay,{rootfs}",
        "root=/dev/ubda",
        "rw",
        f"mem={memory_mib}M",
        "con=null",
        "con0=fd:0,fd:1",
        "ssl=null",
        "noreboot",
        "panic=1",
        "init=/bin/sh",
        "--",
        "-c",
        '"mount -t hostfs -o ro none /mnt && exec /bin/sh /mnt/boot.sh"',
    ]


def qemu_command(kernel, initrd, rootfs, work, share, output, memory_mib):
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
    for i, name in enumerate(
        ("build.log", "artifacts.tar.gz", "kernel", "status", "guest-os")
    ):
        cmd += [
            "-chardev",
            f"file,id=out{i},path={output / name}",
            "-device",
            f"virtserialport,chardev=out{i},name={name}",
        ]
    return cmd


def run(args):
    recipes = json.loads((BUILD / "recipes.json").read_text())
    if args.case not in recipes:
        raise ValueError(f"No local build recipe for {args.case}")
    record = json.loads((ROOT / "cases" / args.case / "vm" / "manifest.json").read_text())
    if record["case_id"] != args.case:
        raise ValueError("Manifest case mismatch")
    if args.timeout <= 0:
        raise ValueError("Expected a positive build timeout")
    memory_mib = (
        args.memory_mib
        if args.memory_mib is not None
        else (2048 if args.initrd else 1536)
    )
    if memory_mib <= 0:
        raise ValueError("Expected positive guest RAM in MiB")
    recipe = recipes[args.case]
    deps = args.dependencies.resolve(strict=True)
    manifest_bytes = (deps / "bundle.json").read_bytes()
    if hashlib.sha256(manifest_bytes).hexdigest() != record["dependencies_sha256"]:
        raise ValueError("Dependency manifest checksum mismatch")
    manifest = json.loads(manifest_bytes)
    if (
        manifest["case_id"] != args.case
        or manifest["fixed_commit"] != record["fixed_commit"]
    ):
        raise ValueError("Dependency bundle belongs to a different source revision")
    kernel, rootfs = (p.resolve(strict=True) for p in (args.kernel, args.rootfs))
    if digest(kernel) != record["image"]["kernel_sha256"] or digest(rootfs) != record["image"]["rootfs_sha256"]:
        raise ValueError("Guest kernel or root filesystem checksum mismatch")
    if bool(args.initrd) != (record["image"]["backend"] == "qemu"):
        raise ValueError("Guest backend does not match case manifest")
    if args.initrd and digest(args.initrd) != record["image"]["initrd_sha256"]:
        raise ValueError("Guest initrd checksum mismatch")
    out = args.out.resolve()
    with tempfile.TemporaryDirectory(prefix="vb-build-") as tmp:
        work = Path(tmp)
        share = work / "share"
        seed = share / "input"
        output = share / "output"
        seed.mkdir(parents=True)
        output.mkdir(mode=0o700)
        shutil.copyfile(BUILD / "boot.sh", share / "boot.sh")
        shutil.copyfile(BUILD / (recipe["engine"] + ".sh"), seed / "build.sh")
        project = seed / "project.tar.gz"
        shutil.copyfile(args.source_archive, project)
        if digest(project) != record["archive_sha256"]:
            raise ValueError("Source archive checksum mismatch")
        for name, checksum in manifest["files"].items():
            rel = Path(name)
            if (
                not rel.parts
                or rel.is_absolute()
                or ".." in rel.parts
                or rel.parts[0]
                in {"project.tar.gz", "build.sh", "module", "target", "install-debs"}
            ):
                raise ValueError(f"Invalid dependency path {rel}")
            target = seed / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            source = (deps / rel).resolve(strict=True)
            if not source.is_relative_to(deps):
                raise ValueError(f"Dependency is outside its bundle: {rel}")
            shutil.copyfile(source, target)
            if digest(target) != checksum:
                raise ValueError(f"Dependency checksum mismatch: {rel}")
        if recipe.get("install_debs"):
            if not list((seed / "system-packages").glob("*.deb")):
                raise ValueError("Missing Debian system packages")
            (seed / "install-debs").touch()
        for key in ("module", "target"):
            if key in recipe:
                (seed / key).write_text(recipe[key] + "\n")
        if args.initrd:
            cmd = qemu_command(
                kernel, args.initrd, rootfs, work, share, output, memory_mib
            )
        else:
            cmd = uml_command(kernel, rootfs, work, share, memory_mib)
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
        for name in ("build.log", "artifacts.tar.gz"):
            source = output / name
            if source.is_file() and not source.is_symlink() and source.stat().st_size:
                shutil.move(source, out / name)
        guest_rc = (
            (output / "status").read_text().strip()
            if (output / "status").is_file()
            else None
        )
        artifact = out / "artifacts.tar.gz"
        passed = rc == 0 and guest_rc == "0" and has_complete_artifacts(artifact)
        report = {
            "case_id": args.case,
            "fixed_commit": record["fixed_commit"],
            "source_sha256": record["archive_sha256"],
            "guest": (output / "guest-os").read_text().strip()
            if (output / "guest-os").is_file()
            else None,
            "backend": "qemu" if args.initrd else "uml",
            "kernel": (output / "kernel").read_text().strip()
            if (output / "kernel").is_file()
            else None,
            "kernel_sha256": digest(kernel),
            "memory_mib": memory_mib,
            "scope": recipe["scope"],
            "build_status": "passed" if passed else "failed",
            "vm_exit_code": rc,
            "build_exit_code": guest_rc,
            "dependencies_sha256": hashlib.sha256(manifest_bytes).hexdigest(),
            "rootfs_file": rootfs.name,
            "boot_script_sha256": digest(share / "boot.sh"),
            "recipe_sha256": digest(seed / "build.sh"),
            "artifact_sha256": digest(artifact) if passed else None,
        }
        pending = out / "result.tmp"
        pending.write_text(json.dumps(report, indent=2) + "\n")
        pending.replace(out / "result.json")
        print(json.dumps(report))
        return 0 if passed else 1
