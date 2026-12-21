"""Full-project workspace lifecycle and real-environment guest grading."""

import argparse
import csv
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile
import uuid
from pathlib import Path

import vm_build

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "vm" / "build"
VERIFY = ROOT / "vm" / "verify"

DEFAULT_DOCKER_IMAGE = "vulnbench-vm-debian13:v2"
DEFAULT_AGENTS_DOCKER_IMAGE = "vulnbench-vm-debian13-agents:v2"
VM_IMAGE_ROLE_LABEL = "vm-debian-build-v2"
SUPPORTED_CONTAINER_AGENTS = ("codex", "antigravity", "opencode")

ISSUE_GRANULARITIES = ("coarse", "fine")
DEFAULT_ISSUE_GRANULARITY = "coarse"
ISSUE_FILENAME_BY_GRANULARITY = {
    "coarse": "ISSUE_COARSE.md",
    "fine": "ISSUE_FINE.md",
}

PUBLISHED_TIER1_15 = (
    "C001",
    "C005",
    "C016",
    "C018",
    "C022",
    "C024",
    "C026",
    "C033",
    "C039",
    "C046",
    "C047",
    "C052",
    "C085",
    "C102",
    "C109",
)

PUBLISHED_TIER1_L1_24 = (
    "C001",
    "C007",
    "C009",
    "C012",
    "C015",
    "C016",
    "C018",
    "C022",
    "C024",
    "C026",
    "C033",
    "C039",
    "C042",
    "C046",
    "C047",
    "C052",
    "C069",
    "C085",
    "C086",
    "C096",
    "C102",
    "C104",
    "C105",
    "C109",
)

PUBLISHED_TIER1_L2_12 = (
    "C002",
    "C005",
    "C014",
    "C037",
    "C049",
    "C050",
    "C057",
    "C058",
    "C063",
    "C080",
    "C082",
    "C093",
)

PUBLISHED_TIER1_L1L2_36 = tuple(sorted(PUBLISHED_TIER1_L1_24 + PUBLISHED_TIER1_L2_12))

PUBLISHED_TIER1_L1_26 = tuple(sorted(PUBLISHED_TIER1_L1_24 + ("C112", "C114")))

PUBLISHED_TIER1_L2_36 = tuple(
    sorted(
        PUBLISHED_TIER1_L2_12
        + (
            # v3: Python / C++ / Qt6 / Node / Electron IPC (13)
            "C004",
            "C023",
            "C031",
            "C048",
            "C075",
            "C077",
            "C078",
            "C083",
            "C087",
            "C097",
            "C108",
            "C110",
            "C115",
            # v4: Rust/Cargo backend (7 L2; C112 is in L1_26)
            "C021",
            "C027",
            "C038",
            "C056",
            "C064",
            "C095",
            "C107",
            # v5: Tauri & Wasmtime Cargo dep (4 L2; C114 is in L1_26)
            "C029",
            "C053",
            "C059",
            "C079",
        )
    )
)

PUBLISHED_TIER1_LINUX_62 = tuple(sorted(PUBLISHED_TIER1_L1_26 + PUBLISHED_TIER1_L2_36))

PUBLISHED_TIER1_L1_36 = tuple(
    sorted(
        PUBLISHED_TIER1_L1_26
        + (
            # v6 Wave 1 L1 (6)
            "C117",
            "C118",
            "C119",
            "C120",
            "C124",
            "C125",
            # v7 Wave 2 L1 (4)
            "C129",
            "C133",
            "C134",
            "C138",
        )
    )
)

PUBLISHED_TIER1_L2_48 = tuple(
    sorted(
        PUBLISHED_TIER1_L2_36
        + (
            # v6 Wave 1 L2 (6)
            "C121",
            "C122",
            "C123",
            "C126",
            "C127",
            "C128",
            # v7 Wave 2 L2 (6)
            "C130",
            "C131",
            "C132",
            "C135",
            "C136",
            "C137",
        )
    )
)

PUBLISHED_TIER1_LINUX_84 = tuple(sorted(PUBLISHED_TIER1_L1_36 + PUBLISHED_TIER1_L2_48))

PUBLISHED_TIER1_L1_40 = tuple(
    sorted(
        PUBLISHED_TIER1_L1_36
        + (
            # v8 Wave 3 L1 (4)
            "C139",
            "C140",
            "C141",
            "C153",
        )
    )
)

PUBLISHED_TIER1_L2_60 = tuple(
    sorted(
        PUBLISHED_TIER1_L2_48
        + (
            # v8 Wave 3 L2 (12)
            "C142",
            "C143",
            "C144",
            "C145",
            "C146",
            "C147",
            "C148",
            "C149",
            "C150",
            "C151",
            "C152",
            "C154",
        )
    )
)

PUBLISHED_TIER1_LINUX_100 = tuple(sorted(PUBLISHED_TIER1_L1_40 + PUBLISHED_TIER1_L2_60))

PUBLISHED_TIER1_L1_44 = tuple(
    sorted(
        PUBLISHED_TIER1_L1_40
        + (
            # v9 Wave 4 L1 (4)
            "C155",
            "C156",
            "C160",
            "C164",
        )
    )
)

PUBLISHED_TIER1_L2_68 = tuple(
    sorted(
        PUBLISHED_TIER1_L2_60
        + (
            # v9 Wave 4 L2 (8)
            "C157",
            "C158",
            "C159",
            "C161",
            "C162",
            "C163",
            "C165",
            "C166",
        )
    )
)

PUBLISHED_TIER1_LINUX_112 = tuple(sorted(PUBLISHED_TIER1_L1_44 + PUBLISHED_TIER1_L2_68))

PUBLISHED_TIER1_L1_45 = tuple(
    sorted(
        PUBLISHED_TIER1_L1_44
        + (
            # v10 Wave 5 L1 (1)
            "C174",
        )
    )
)

PUBLISHED_TIER1_L2_75 = tuple(
    sorted(
        PUBLISHED_TIER1_L2_68
        + (
            # v10 Wave 5 L2 (7)
            "C167",
            "C168",
            "C169",
            "C170",
            "C171",
            "C172",
            "C173",
        )
    )
)

PUBLISHED_TIER1_LINUX_120 = tuple(sorted(PUBLISHED_TIER1_L1_45 + PUBLISHED_TIER1_L2_75))

PUBLISHED_TIER1_L1_49 = tuple(
    sorted(
        PUBLISHED_TIER1_L1_45
        + (
            # v11 Wave 6 L1 (4)
            "C175",
            "C176",
            "C177",
            "C178",
        )
    )
)

PUBLISHED_TIER1_L2_79 = tuple(
    sorted(
        PUBLISHED_TIER1_L2_75
        + (
            # v11 Wave 6 L2 (4)
            "C179",
            "C180",
            "C181",
            "C182",
        )
    )
)

PUBLISHED_TIER1_LINUX_128 = tuple(sorted(PUBLISHED_TIER1_L1_49 + PUBLISHED_TIER1_L2_79))

PUBLISHED_TIER1_L1_53 = tuple(
    sorted(
        PUBLISHED_TIER1_L1_49
        + (
            # v12 Wave 7 L1 (4)
            "C183",
            "C185",
            "C189",
            "C190",
        )
    )
)

PUBLISHED_TIER1_L2_83 = tuple(
    sorted(
        PUBLISHED_TIER1_L2_79
        + (
            # v12 Wave 7 L2 (4)
            "C184",
            "C186",
            "C187",
            "C188",
        )
    )
)

PUBLISHED_TIER1_LINUX_136 = tuple(sorted(PUBLISHED_TIER1_L1_53 + PUBLISHED_TIER1_L2_83))

PUBLISHED_TIER1_L1_55 = tuple(
    sorted(
        PUBLISHED_TIER1_L1_53
        + (
            # v13 Wave 8 L1 (2)
            "C191",
            "C194",
        )
    )
)

PUBLISHED_TIER1_L2_89 = tuple(
    sorted(
        PUBLISHED_TIER1_L2_83
        + (
            # v13 Wave 8 L2 (6)
            "C192",
            "C193",
            "C195",
            "C196",
            "C197",
            "C198",
        )
    )
)

PUBLISHED_TIER1_LINUX_144 = tuple(sorted(PUBLISHED_TIER1_L1_55 + PUBLISHED_TIER1_L2_89))

PUBLISHED_TIER1_L1_58 = tuple(
    sorted(
        PUBLISHED_TIER1_L1_55
        + (
            # v14 Wave 9 L1 (3)
            "C200",
            "C205",
            "C206",
        )
    )
)

PUBLISHED_TIER1_L2_94 = tuple(
    sorted(
        PUBLISHED_TIER1_L2_89
        + (
            # v14 Wave 9 L2 (5)
            "C199",
            "C201",
            "C202",
            "C203",
            "C204",
        )
    )
)

PUBLISHED_TIER1_LINUX_152 = tuple(sorted(PUBLISHED_TIER1_L1_58 + PUBLISHED_TIER1_L2_94))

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
    build_img = sub.add_parser(
        "vm-build-image",
        help="Build the reproducible offline Debian 13 Docker image used by vm-shell and vm-grade",
    )
    build_img.add_argument(
        "--tag",
        default=DEFAULT_DOCKER_IMAGE,
        help=f"Docker image tag to build (default: {DEFAULT_DOCKER_IMAGE})",
    )
    build_img.add_argument(
        "--ca-file",
        type=Path,
        help="Optional custom CA certificate bundle for corporate HTTPS proxies",
    )

    build_agents_img = sub.add_parser(
        "vm-build-agents-image",
        help="Build the agent-overlay Docker image (Codex CLI, Antigravity CLI, OpenCode) on top of vulnbench-vm-debian13:v2",
    )
    build_agents_img.add_argument(
        "--tag",
        default=DEFAULT_AGENTS_DOCKER_IMAGE,
        help=f"Overlay Docker image tag to build (default: {DEFAULT_AGENTS_DOCKER_IMAGE})",
    )
    build_agents_img.add_argument(
        "--base-image",
        default=DEFAULT_DOCKER_IMAGE,
        help=f"Base offline toolchain image tag (default: {DEFAULT_DOCKER_IMAGE})",
    )
    build_agents_img.add_argument(
        "--agents",
        default=",".join(SUPPORTED_CONTAINER_AGENTS),
        help=(
            "Comma-separated subset of container CLIs to install "
            f"(default: {','.join(SUPPORTED_CONTAINER_AGENTS)})"
        ),
    )
    build_agents_img.add_argument(
        "--codex-version",
        default="latest",
        help="npm version tag for @openai/codex (default: latest)",
    )
    build_agents_img.add_argument(
        "--opencode-pkg",
        default="@opencode/cli",
        help="npm package name for OpenCode (default: @opencode/cli; use opencode-ai for v1)",
    )
    build_agents_img.add_argument(
        "--opencode-version",
        default="latest",
        help="npm version tag for OpenCode (default: latest)",
    )
    build_agents_img.add_argument(
        "--ca-file",
        type=Path,
        help="Optional custom CA certificate bundle for corporate HTTPS proxies",
    )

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
    prep.add_argument(
        "--docker-image",
        default=DEFAULT_DOCKER_IMAGE,
        help=f"Default Docker image tag recorded in task.json (default: {DEFAULT_DOCKER_IMAGE})",
    )
    prep.add_argument(
        "--issue-granularity",
        choices=ISSUE_GRANULARITIES,
        default=DEFAULT_ISSUE_GRANULARITY,
        help=f"Issue description granularity to mount as ISSUE.md (default: {DEFAULT_ISSUE_GRANULARITY})",
    )

    shell = sub.add_parser(
        "vm-shell",
        help="Run an interactive shell or command inside the offline isolated Docker container for a full-project workspace",
    )
    shell.add_argument("workspace", type=Path)
    shell.add_argument(
        "--docker-image",
        help=f"Override Docker image tag (defaults to task.json or {DEFAULT_DOCKER_IMAGE})",
    )
    shell.add_argument("--memory-mib", type=int, default=2048)
    shell.add_argument("--pids-limit", type=int, default=512)
    shell.add_argument(
        "--container-name",
        help="Optional explicit Docker container name (enables host cleanup on timeout)",
    )
    shell.add_argument("command", nargs=argparse.REMAINDER)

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
        help="Isolated guest backend (auto detects from --docker-image / --initrd / --kernel; defaults to docker when no VM image args are given)",
    )
    grade.add_argument("--kernel", type=Path)
    grade.add_argument("--rootfs", type=Path)
    grade.add_argument("--initrd", type=Path)
    grade.add_argument(
        "--docker-image",
        help=f"Offline linux/amd64 Docker image containing the Debian build toolchain (default for docker backend: {DEFAULT_DOCKER_IMAGE})",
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


_HUNK_HEADER_RE = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")
_SYMLINK_MODE_RE = re.compile(r"^(?:old|new|new file|deleted file) mode 120\d\d\d$")


def _unquote_git_path(raw_path):
    cleaned = raw_path.strip()
    if len(cleaned) >= 2 and cleaned[0] == '"' and cleaned[-1] == '"':
        inner = cleaned[1:-1]
        if "\\" in inner:
            raise ValueError(f"Escaped quoted patch path is not allowed: {raw_path!r}")
        cleaned = inner
    return cleaned


def _parse_diff_git_paths(line):
    rest = line[len("diff --git ") :].strip()
    parts = rest.split()
    if len(parts) == 2 and parts[0].startswith("a/") and parts[1].startswith("b/"):
        return parts[0], parts[1]
    m = re.match(r'^"a/([^"]+)" "b/([^"]+)"$', rest)
    if m:
        return "a/" + m.group(1), "b/" + m.group(2)
    if rest.startswith("a/") and " b/" in rest:
        idx = rest.find(" b/")
        a_path = rest[:idx]
        b_path = rest[idx + 1 :]
        if a_path[2:] == b_path[2:]:
            return a_path, b_path
    raise ValueError(f"Malformed diff header: {line!r}")


def _validate_relpath(raw_path):
    cleaned = _unquote_git_path(raw_path)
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
    old_rem = 0
    new_rem = 0
    for line in patch_text.splitlines():
        if old_rem > 0 or new_rem > 0:
            if line.startswith("\\"):
                continue
            if (line.startswith(" ") or line == "") and old_rem > 0 and new_rem > 0:
                old_rem -= 1
                new_rem -= 1
                continue
            if line.startswith("-") and old_rem > 0:
                old_rem -= 1
                continue
            if line.startswith("+") and new_rem > 0:
                new_rem -= 1
                continue
            # Unexpected non-hunk line terminates current hunk and is validated as header.
            old_rem = 0
            new_rem = 0

        hunk_match = _HUNK_HEADER_RE.match(line)
        if hunk_match:
            old_rem = int(hunk_match.group(2)) if hunk_match.group(2) is not None else 1
            new_rem = int(hunk_match.group(4)) if hunk_match.group(4) is not None else 1
            continue
        if line.startswith("GIT binary patch") or line.startswith("Binary files "):
            raise ValueError("Binary patches are not allowed")
        if _SYMLINK_MODE_RE.match(line):
            raise ValueError("Symlink changes are not allowed in candidate patches")
        if line.startswith("diff --git "):
            for token in _parse_diff_git_paths(line):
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
    dest_resolved = destination.resolve()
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
            top_components.add(rel.parts[0])
            valid_members.append(member)

        strip_prefix = None
        if len(top_components) == 1:
            sole = next(iter(top_components))
            # Strip GitHub-style single root wrapper dir (e.g. repo-commit/...) when all files sit inside it.
            has_nested = any(len(Path(m.name).parts) > 1 for m in valid_members)
            if has_nested and sole != ".git":
                strip_prefix = sole

        deferred_hardlinks = []
        for member in valid_members:
            rel = Path(member.name)
            if strip_prefix is not None:
                if len(rel.parts) == 1:
                    continue
                rel = Path(*rel.parts[1:])
            if not rel.parts or ".git" in rel.parts:
                continue

            if member.issym():
                if "\x00" in member.linkname:
                    raise ValueError(f"Unsafe archive link target {member.linkname!r} for {member.name!r}")
                link_target = Path(member.linkname)
                if link_target.is_absolute():
                    raise ValueError(
                        f"Unsafe archive link target {member.linkname!r} for {member.name!r}"
                    )
                norm_target = os.path.normpath((rel.parent / link_target).as_posix())
                if (
                    norm_target == ".."
                    or norm_target.startswith("../")
                    or os.path.isabs(norm_target)
                ):
                    raise ValueError(
                        f"Unsafe archive link target {member.linkname!r} for {member.name!r}"
                    )
                parent_resolved = (dest_resolved / rel.parent).resolve()
                if parent_resolved != dest_resolved and not parent_resolved.is_relative_to(
                    dest_resolved
                ):
                    raise ValueError(f"Archive member escapes destination: {member.name}")
                parent_resolved.mkdir(parents=True, exist_ok=True)
                target = parent_resolved / rel.name
                if target.is_symlink() or target.exists():
                    target.unlink()
                os.symlink(member.linkname, target)
                continue

            if member.islnk():
                link_rel = Path(member.linkname)
                if link_rel.is_absolute() or ".." in link_rel.parts:
                    raise ValueError(
                        f"Unsafe archive link target {member.linkname!r} for {member.name!r}"
                    )
                if strip_prefix is not None:
                    if not link_rel.parts or link_rel.parts[0] != strip_prefix or len(link_rel.parts) == 1:
                        raise ValueError(
                            f"Unsafe archive link target {member.linkname!r} for {member.name!r}"
                        )
                    link_rel = Path(*link_rel.parts[1:])
                if not link_rel.parts or ".git" in link_rel.parts:
                    raise ValueError(
                        f"Unsafe archive link target {member.linkname!r} for {member.name!r}"
                    )
                deferred_hardlinks.append((rel, link_rel, member.name))
                continue

            parent_resolved = (dest_resolved / rel.parent).resolve()
            if parent_resolved != dest_resolved and not parent_resolved.is_relative_to(
                dest_resolved
            ):
                raise ValueError(f"Archive member escapes destination: {member.name}")
            target = parent_resolved / rel.name
            if member.isdir():
                if target.is_symlink():
                    raise ValueError(f"Archive directory collides with symlink: {member.name}")
                target.mkdir(parents=True, exist_ok=True)
            elif member.isfile():
                parent_resolved.mkdir(parents=True, exist_ok=True)
                if target.is_symlink():
                    target.unlink()
                extracted = archive.extractfile(member)
                if extracted is None:
                    continue
                with extracted, target.open("wb") as out_stream:
                    shutil.copyfileobj(extracted, out_stream)
                if member.mode & 0o111:
                    target.chmod(0o755)

        for rel, link_rel, raw_name in deferred_hardlinks:
            src_target = (dest_resolved / link_rel).resolve()
            if (
                not src_target.is_relative_to(dest_resolved)
                or src_target.is_symlink()
                or not src_target.is_file()
            ):
                raise ValueError(f"Unsafe hardlink target {link_rel} for {raw_name}")
            parent_resolved = (dest_resolved / rel.parent).resolve()
            if parent_resolved != dest_resolved and not parent_resolved.is_relative_to(
                dest_resolved
            ):
                raise ValueError(f"Archive member escapes destination: {raw_name}")
            parent_resolved.mkdir(parents=True, exist_ok=True)
            dst_target = parent_resolved / rel.name
            if dst_target.is_symlink() or dst_target.exists():
                dst_target.unlink()
            os.link(src_target, dst_target)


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


def build_vm_image(tag=DEFAULT_DOCKER_IMAGE, ca_file=None, root=ROOT):
    """Build the reproducible offline Debian 13 Docker image from vm/Dockerfile."""
    dockerfile = root / "vm" / "Dockerfile"
    if not dockerfile.is_file():
        raise FileNotFoundError(f"Missing VM Dockerfile: {dockerfile}")
    cmd = [
        "docker",
        "build",
        "--platform",
        "linux/amd64",
        "-f",
        str(dockerfile),
        "-t",
        tag,
    ]
    if ca_file is not None:
        cmd += ["--secret", f"id=build-ca,src={Path(ca_file).resolve(strict=True)}"]
    cmd.append(str(root / "vm"))
    subprocess.run(cmd, check=True)
    return inspect_vm_image(tag)


def build_agents_image(
    tag=DEFAULT_AGENTS_DOCKER_IMAGE,
    base_image=DEFAULT_DOCKER_IMAGE,
    agents=SUPPORTED_CONTAINER_AGENTS,
    codex_version="latest",
    opencode_pkg="@opencode/cli",
    opencode_version="latest",
    ca_file=None,
    root=ROOT,
):
    """Build the agent-overlay Docker image from vm/Dockerfile.agents."""
    dockerfile = root / "vm" / "Dockerfile.agents"
    if not dockerfile.is_file():
        raise FileNotFoundError(f"Missing agents Dockerfile: {dockerfile}")
    if isinstance(agents, str):
        selected = [a.strip() for a in agents.split(",") if a.strip()]
    else:
        selected = list(agents)
    unknown = sorted(set(selected) - set(SUPPORTED_CONTAINER_AGENTS))
    if unknown:
        raise ValueError(
            f"Unsupported container agents: {', '.join(unknown)} "
            f"(expected subset of {', '.join(SUPPORTED_CONTAINER_AGENTS)})"
        )
    if not selected:
        raise ValueError("At least one container agent must be selected")

    # Ensure base offline toolchain image exists locally before layering agent CLIs.
    inspect_vm_image(base_image)

    cmd = [
        "docker",
        "build",
        "--platform",
        "linux/amd64",
        "-f",
        str(dockerfile),
        "-t",
        tag,
        "--build-arg",
        f"BASE_IMAGE={base_image}",
        "--build-arg",
        f"INSTALL_CODEX={'1' if 'codex' in selected else '0'}",
        "--build-arg",
        f"CODEX_VERSION={codex_version}",
        "--build-arg",
        f"INSTALL_ANTIGRAVITY={'1' if 'antigravity' in selected else '0'}",
        "--build-arg",
        f"INSTALL_OPENCODE={'1' if 'opencode' in selected else '0'}",
        "--build-arg",
        f"OPENCODE_NPM_PKG={opencode_pkg}",
        "--build-arg",
        f"OPENCODE_VERSION={opencode_version}",
    ]
    if ca_file is not None:
        cmd += ["--secret", f"id=build-ca,src={Path(ca_file).resolve(strict=True)}"]
    cmd.append(str(root / "vm"))
    subprocess.run(cmd, check=True)
    return inspect_vm_image(tag)


def inspect_vm_image(image=DEFAULT_DOCKER_IMAGE):
    """Verify the VM Docker image exists locally and return its digest ID."""
    proc = subprocess.run(
        ["docker", "image", "inspect", image],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(
            f"Docker image {image!r} is not built yet. Run: python3 bench.py vm-build-image --tag {image}"
        )
    info = json.loads(proc.stdout)[0]
    return info["Id"]


def _build_dev_guide(case_id, case_row, recipe):
    engine = (recipe or {}).get("engine", "unknown")
    scope = (recipe or {}).get("scope", "")
    lines = [
        f"# {case_id} 离线隔离环境开发与构建说明",
        "",
        f"- 上游项目：`{case_row['upstream_repo']}`（修复前提交 `{case_row['base_commit']}`）",
        f"- 构建引擎：`{engine}`",
    ]
    if scope:
        lines.append(f"- 构建范围：{scope}")
    lines.extend(
        [
            "",
            "## 容器内目录布局（无外网隔离）",
            "",
            "- `/task/ISSUE.md`（只读）：中文安全缺陷描述与修复目标。",
            "- `/task/source/`（可写）：完整的修复前上游源码仓库（`.git` 只读，禁止修改历史；仅修改工作区文件）。",
            "- `/task/dependencies/`（只读）：离线依赖包（wheels / npm cache / Maven repo / Go modules / JAR 等）。",
            "- `/task/scratch/`（可写）：存放你的复现脚本、测试程序与临时实验文件（不会进入最终补丁）。",
            "- `/build/`（可写且跨命令持久化）：构建工作目录与编译产物目录。",
            "",
            "## 离线构建与运行命令",
            "",
            "在容器内直接运行：",
            "",
            "```bash",
            "build-project",
            "```",
            "",
            "该命令会将 `/task/source` 与 `/task/dependencies` 同步到 `/build` 并执行与评分阶段完全一致的离线完整构建（不会污染 `/task/source`）。构建完成后：",
            "- 编译产物位于 `/build/output/`；",
            "- 若为 Python 题，已安装本项目及全部依赖的虚拟环境位于 `/build/environment/bin/python`；",
            "- 若为 Node.js 题，打包产物位于 `/build/output/*.tgz`，已安装依赖位于 `/build/src/node_modules`；",
            "- 若为 Java/Maven/JNI/Junrar 题，产物 JAR 位于 `/build/output/`；",
            "- 若为 Go 题，产物二进制位于 `/build/output/`；",
            "- 若为 Rust/Cargo 题，离线 vendor 与缓存位于 `/build/vendor`、`/build/home/cargo` 与 `/build/cargo-target`，构建后可在 `/build/src` 中运行 `CARGO_HOME=/build/home/cargo CARGO_TARGET_DIR=/build/cargo-target cargo test --offline ...`；",
            "- 若为 C/C++/Qt6 题，编译产物位于 `/build/output/`（镜像已预装 `Qt6Core`、`gtk+-3.0`、`webkit2gtk-4.1`、`clang`、`meson`）；",
            "- 若为 PHP/Composer 题，PHP 8.4 运行时位于 `/build/php`，打包产物位于 `/build/output/grav.tar.gz`。",
            "",
            "## 提交前自检",
            "",
            "```bash",
            "git -C /task/source status",
            "git -C /task/source diff",
            "```",
            "",
            "请确保不要在 `/task/source/` 中遗留临时文件、二进制文件或符号链接。",
            "",
        ]
    )
    return "\n".join(lines)


def resolve_issue_path(case_id, issue_granularity=DEFAULT_ISSUE_GRANULARITY, root=ROOT):
    """Resolve the coarse or fine issue description path for a benchmark case."""
    if issue_granularity not in ISSUE_FILENAME_BY_GRANULARITY:
        raise ValueError(
            f"Unsupported issue granularity: {issue_granularity!r} "
            f"(expected one of {', '.join(ISSUE_GRANULARITIES)})"
        )
    path = root / "cases" / case_id / ISSUE_FILENAME_BY_GRANULARITY[issue_granularity]
    if not path.is_file():
        raise FileNotFoundError(f"Missing {issue_granularity} issue file: {path}")
    return path


def prepare_workspace(
    case_id,
    source_archive,
    out_dir,
    dependencies=None,
    docker_image=DEFAULT_DOCKER_IMAGE,
    issue_granularity=DEFAULT_ISSUE_GRANULARITY,
    root=ROOT,
):
    case_row = _load_csv_case(case_id, root=root)
    issue_path = resolve_issue_path(
        case_id, issue_granularity=issue_granularity, root=root
    )
    out = out_dir.resolve()
    if out.exists():
        raise FileExistsError(f"Workspace path already exists: {out}")

    recipes_path = root / "vm" / "build" / "recipes.json"
    recipe = None
    if recipes_path.is_file():
        recipes = json.loads(recipes_path.read_text(encoding="utf-8"))
        recipe = recipes.get(case_id)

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
        base_head_commit = _git(source_dir, "rev-parse", "HEAD").decode("utf-8").strip()

        orig_issue = issue_path.read_text(encoding="utf-8")
        full_issue = (
            orig_issue.rstrip()
            + "\n\n---\n\n"
            + "## 完整项目与真实环境工作区说明\n\n"
            + f"- 本工作区 `source/` 包含上游项目 `{case_row['upstream_repo']}` 位于修复前提交 `{case_row['base_commit']}` 的**完整源码仓库**（已剥离上游 Git 历史）。\n"
            + "- 请先阅读 `DEV_GUIDE.md`，在隔离容器内可随时执行 `build-project` 对当前 `source/` 执行完整离线构建，并在 `scratch/` 编写复现与回归验证脚本。\n"
            + "- 请直接在 `source/` 内修复并导出以 `source/` 为根的 unified diff（可通过 `python3 bench.py vm-collect` 回收）。\n"
            + "- 评分阶段将在全新隔离的真实 Linux 环境中对完整项目应用补丁、离线重新构建并执行真实漏洞 PoC 与功能回归测试（不使用内存替身）。\n"
        )
        (out / "ISSUE.md").write_text(full_issue, encoding="utf-8")
        (out / "DEV_GUIDE.md").write_text(
            _build_dev_guide(case_id, case_row, recipe), encoding="utf-8"
        )

        (out / "scratch").mkdir()
        (out / ".work").mkdir()

        build_env_dir = out / "build-env"
        build_env_dir.mkdir()
        dev_build_src = root / "vm" / "build" / "dev_build.sh"
        if dev_build_src.is_file():
            dst_helper = build_env_dir / "build-project"
            shutil.copyfile(dev_build_src, dst_helper)
            dst_helper.chmod(0o755)
        if recipe is not None:
            engine_script = root / "vm" / "build" / f"{recipe['engine']}.sh"
            if engine_script.is_file():
                shutil.copyfile(engine_script, build_env_dir / "build.sh")
            for key in ("module", "target"):
                if key in recipe:
                    (build_env_dir / key).write_text(recipe[key] + "\n", encoding="utf-8")

        if dependencies is not None:
            deps_src = dependencies.resolve(strict=True)
            shutil.copytree(deps_src, out / "dependencies")

        meta = {
            "case_id": case_id,
            "project": case_row["upstream_repo"],
            "base_commit": case_row["base_commit"],
            "base_head_commit": base_head_commit,
            "engine": (recipe or {}).get("engine"),
            "docker_image": docker_image,
            "issue_granularity": issue_granularity,
            "workspace_mode": "full_project",
            "source_archive_sha256": vm_build.digest(source_archive.resolve(strict=True)),
            "has_dependencies": dependencies is not None,
        }
        (out / "task.json").write_text(
            json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
        )

        if os.getuid() == 0:
            for name in ("ISSUE.md", "DEV_GUIDE.md", "build-env", "source", "scratch", ".work"):
                target = out / name
                if target.exists():
                    os.chown(target, 65534, 65534)
                    if target.is_dir():
                        for path in target.rglob("*"):
                            if not path.is_symlink():
                                os.chown(path, 65534, 65534)
            deps_dst = out / "dependencies"
            if deps_dst.is_dir():
                os.chown(deps_dst, 65534, 65534)
                for path in deps_dst.rglob("*"):
                    if not path.is_symlink():
                        os.chown(path, 65534, 65534)
    except Exception:
        shutil.rmtree(out, ignore_errors=True)
        raise
    return meta


def docker_shell_command(
    workspace,
    command=None,
    image=None,
    memory_mib=2048,
    pids_limit=512,
    tty=False,
    container_name=None,
    extra_mounts=None,
    extra_env=None,
):
    """Build the offline isolated Docker command for a full-project vm-prepare workspace."""
    ws = Path(workspace).resolve(strict=True)
    meta = json.loads((ws / "task.json").read_text(encoding="utf-8"))
    if meta.get("workspace_mode") != "full_project":
        raise ValueError(f"Expected a full_project workspace at {ws}")
    selected_image = image or meta.get("docker_image") or DEFAULT_DOCKER_IMAGE
    if memory_mib <= 0:
        raise ValueError("Expected positive container memory in MiB")
    if pids_limit <= 0:
        raise ValueError("Expected positive pids limit")

    uid, gid = os.getuid(), os.getgid()
    if uid == 0:
        uid, gid = 65534, 65534

    for req_dir in ("scratch", ".work", "build-env"):
        (ws / req_dir).mkdir(exist_ok=True)

    args = [
        "docker",
        "run",
        "--rm",
        "--platform",
        "linux/amd64",
        "--network",
        "none",
        "--read-only",
        "--cap-drop",
        "ALL",
        "--security-opt",
        "no-new-privileges",
        "--pids-limit",
        str(pids_limit),
        "--memory",
        f"{memory_mib}m",
        "--tmpfs",
        "/tmp:exec,size=1g",
        "--user",
        f"{uid}:{gid}",
        "-w",
        "/task",
        "-e",
        "PATH=/task/build-env:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
        "-e",
        "HOME=/tmp",
        "-e",
        "LANG=C.UTF-8",
        "-e",
        "LC_ALL=C.UTF-8",
        "-e",
        "PYTHONDONTWRITEBYTECODE=1",
        "-i",
    ]
    if extra_env:
        for key, val in extra_env.items():
            if not key or "=" in key or "\n" in key or "\x00" in key:
                raise ValueError(f"Unsupported container env var name: {key!r}")
            args.extend(["-e", f"{key}={val}"])
    if container_name:
        args.extend(["--name", container_name])
    if tty:
        args.append("-t")

    mounts = [
        ("ISSUE.md", "/task/ISSUE.md", False, True),
        ("DEV_GUIDE.md", "/task/DEV_GUIDE.md", False, False),
        ("build-env", "/task/build-env", False, True),
        ("dependencies", "/task/dependencies", False, False),
        ("source", "/task/source", True, True),
        ("source/.git", "/task/source/.git", False, True),
        ("scratch", "/task/scratch", True, True),
        (".work", "/build", True, True),
    ]
    for rel, dst, writable, required in mounts:
        path = ws / rel
        if not path.exists():
            if required:
                raise FileNotFoundError(f"Required workspace entry missing: {path}")
            continue
        if path.resolve(strict=True) != path or "," in str(path):
            raise ValueError(f"Unsupported workspace mount path: {path}")
        args.extend(
            [
                "--mount",
                f"type=bind,src={path},dst={dst}" + ("" if writable else ",readonly"),
            ]
        )

    if extra_mounts:
        for src_raw, dst, writable in extra_mounts:
            src_path = Path(src_raw).resolve(strict=True)
            if "," in str(src_path) or "," in dst or not dst.startswith("/"):
                raise ValueError(f"Unsupported extra mount: {src_path} -> {dst}")
            args.extend(
                [
                    "--mount",
                    f"type=bind,src={src_path},dst={dst}" + ("" if writable else ",readonly"),
                ]
            )

    cmd_args = list(command or [])
    if cmd_args[:1] == ["--"]:
        cmd_args = cmd_args[1:]
    return [*args, selected_image, *(cmd_args or ["/bin/bash"])]


def shell_workspace(
    workspace,
    command=None,
    image=None,
    memory_mib=2048,
    pids_limit=512,
    container_name=None,
):
    """Run an interactive shell or single command inside the isolated Docker workspace container."""
    ws = Path(workspace).resolve(strict=True)
    meta = json.loads((ws / "task.json").read_text(encoding="utf-8"))
    selected_image = image or meta.get("docker_image") or DEFAULT_DOCKER_IMAGE
    image_id = inspect_vm_image(selected_image)
    cmd = docker_shell_command(
        ws,
        command=command,
        image=image_id,
        memory_mib=memory_mib,
        pids_limit=pids_limit,
        tty=bool(sys.stdin.isatty() and sys.stdout.isatty() and not command),
        container_name=container_name,
    )
    return subprocess.run(cmd).returncode


def collect_patch(workspace, out_patch):
    ws = workspace.resolve(strict=True)
    source = ws / "source"
    if not (source / ".git").is_dir():
        raise ValueError(f"Expected initialized git repo at {source}")
    task_json = ws / "task.json"
    if task_json.is_file():
        meta = json.loads(task_json.read_text(encoding="utf-8"))
        expected_head = meta.get("base_head_commit")
        if expected_head:
            actual_head = _git(source, "rev-parse", "HEAD").decode("utf-8").strip()
            if actual_head != expected_head:
                raise ValueError(
                    f"Workspace git HEAD was modified ({actual_head} != {expected_head})"
                )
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


def _docker_eval_command(image, share, output, memory_mib, container_name=None):
    (share / "container").touch()
    cmd = [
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
    ]
    if container_name:
        cmd.extend(["--name", container_name])
    cmd.extend(
        [
            "-v",
            f"{share}:/mnt:ro",
            "-v",
            f"{output}:/mnt/output:rw",
            "--entrypoint",
            "/bin/sh",
            image,
            "/mnt/boot.sh",
        ]
    )
    return cmd


def _force_remove_docker_container(container_name):
    """Best-effort forced removal of a Docker container after a host-side timeout."""
    if not container_name:
        return
    try:
        subprocess.run(
            ["docker", "rm", "-f", container_name],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=15,
        )
    except (OSError, subprocess.SubprocessError):
        pass


def _resolve_backend(args, record):
    if args.backend != "auto":
        return args.backend
    if args.docker_image:
        return "docker"
    if args.initrd:
        return "qemu"
    if args.kernel and args.rootfs:
        return "uml"
    return "docker"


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
        patch_text = patch_path.read_bytes().decode("utf-8")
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
    docker_image = args.docker_image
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
        docker_image = docker_image or DEFAULT_DOCKER_IMAGE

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
        if backend == "docker":
            os.chmod(output, 0o777)

        shutil.copyfile(build_dir / "eval_boot.sh", share / "boot.sh")
        (share / "boot.sh").chmod(0o755)
        shutil.copyfile(build_dir / (recipe["engine"] + ".sh"), seed / "build.sh")
        shutil.copyfile(verify_script, seed / "verify.sh")
        if patch_text.strip():
            (seed / "candidate.patch").write_bytes(patch_text.encode("utf-8"))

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

        docker_container_name = None
        if backend == "qemu":
            cmd = _qemu_eval_command(
                kernel, initrd, rootfs, work, share, output, memory_mib
            )
        elif backend == "uml":
            cmd = vm_build.uml_command(kernel, rootfs, work, share, memory_mib)
        else:
            docker_container_name = f"vb-grade-{args.case.lower()}-{uuid.uuid4().hex[:10]}"
            cmd = _docker_eval_command(
                docker_image,
                share,
                output,
                memory_mib,
                container_name=docker_container_name,
            )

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
                    _force_remove_docker_container(docker_container_name)
                    try:
                        os.killpg(proc.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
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
            and verify_rc not in (None, "0", "skipped")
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
            "docker_image": docker_image if backend == "docker" else None,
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
    if args.cmd == "vm-build-image":
        img_id = build_vm_image(tag=args.tag, ca_file=args.ca_file)
        print(json.dumps({"tag": args.tag, "image_id": img_id}, ensure_ascii=False))
        return 0
    if args.cmd == "vm-build-agents-image":
        img_id = build_agents_image(
            tag=args.tag,
            base_image=args.base_image,
            agents=args.agents,
            codex_version=args.codex_version,
            opencode_pkg=args.opencode_pkg,
            opencode_version=args.opencode_version,
            ca_file=args.ca_file,
        )
        print(json.dumps({"tag": args.tag, "image_id": img_id}, ensure_ascii=False))
        return 0
    if args.cmd == "vm-prepare":
        meta = prepare_workspace(
            args.case,
            args.source_archive,
            args.out,
            dependencies=args.dependencies,
            docker_image=args.docker_image,
            issue_granularity=args.issue_granularity,
        )
        print(json.dumps(meta, ensure_ascii=False))
        return 0
    if args.cmd == "vm-shell":
        return shell_workspace(
            args.workspace,
            command=args.command,
            image=args.docker_image,
            memory_mib=args.memory_mib,
            pids_limit=args.pids_limit,
            container_name=args.container_name,
        )
    if args.cmd == "vm-collect":
        out = collect_patch(args.workspace, args.out)
        print(out)
        return 0
    if args.cmd == "vm-grade":
        return grade_case(args)
    raise ValueError(f"Unsupported vm_eval command: {args.cmd}")
