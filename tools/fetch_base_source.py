"""Fetch and normalize a benchmark case's upstream base_commit full source archive."""

import argparse
import csv
import hashlib
import json
import shutil
import subprocess
import tarfile
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha256_file(path):
    with path.open("rb") as stream:
        if hasattr(hashlib, "file_digest"):
            return hashlib.file_digest(stream, "sha256").hexdigest()
        h = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
        return h.hexdigest()


def load_case_row(case_id, root=ROOT):
    with (root / "cases.csv").open(newline="", encoding="utf-8") as handle:
        for row in csv.DictReader(handle):
            if row["case_id"] == case_id:
                return row
    raise ValueError(f"Unknown case {case_id}")


def verify_base_provenance(case_id, extracted_dir, root=ROOT):
    """Verify full-blob base files against private/<case>/provenance.json when available."""
    prov_path = root / "private" / case_id / "provenance.json"
    if not prov_path.is_file():
        return {"checked_files": 0, "skipped_projected": 0}
    prov = json.loads(prov_path.read_text(encoding="utf-8"))
    base_files = prov.get("files", {}).get("base", {})
    checked = 0
    skipped = 0
    for rel_path, meta in base_files.items():
        if "upstream_lines" in meta or "projection" in meta:
            skipped += 1
            continue
        target = extracted_dir / rel_path
        if not target.is_file():
            raise ValueError(f"Expected upstream base file missing: {rel_path}")
        actual = sha256_file(target)
        if actual != meta["sha256"]:
            raise ValueError(
                f"Base file checksum mismatch for {rel_path}: {actual} != {meta['sha256']}"
            )
        checked += 1
    return {"checked_files": checked, "skipped_projected": skipped}


def _populate_submodules_via_git(repo, base_commit, stage, git_mirror=None):
    """Clone base_commit and initialize submodules into stage when .gitmodules is present."""
    with tempfile.TemporaryDirectory(prefix="vb-submod-", ignore_cleanup_errors=True) as tmp:
        clone_dir = Path(tmp) / "repo"
        remote = str(git_mirror.resolve(strict=True)) if git_mirror is not None else f"https://github.com/{repo}.git"
        subprocess.run(["git", "init", "-q", str(clone_dir)], check=True)
        subprocess.run(["git", "-C", str(clone_dir), "remote", "add", "origin", remote], check=True)
        subprocess.run(
            ["git", "-C", str(clone_dir), "fetch", "--quiet", "--depth=1", "origin", base_commit],
            check=True,
        )
        subprocess.run(
            ["git", "-C", str(clone_dir), "checkout", "--quiet", "FETCH_HEAD"],
            check=True,
        )
        subprocess.run(
            ["git", "-C", str(clone_dir), "submodule", "update", "--init", "--recursive", "--depth=1"],
            check=True,
        )
        # Copy populated submodule directories (without .git metadata) into stage
        sub_paths = subprocess.check_output(
            ["git", "-C", str(clone_dir), "config", "--file", ".gitmodules", "--get-regexp", r"^submodule\..*\.path$"],
            text=True,
        ).splitlines()
        for line in sub_paths:
            parts = line.split(None, 1)
            if len(parts) != 2:
                continue
            rel = Path(parts[1].strip())
            src_sub = clone_dir / rel
            dst_sub = stage / rel
            if not src_sub.is_dir():
                continue
            if dst_sub.exists():
                shutil.rmtree(dst_sub)
            shutil.copytree(
                src_sub,
                dst_sub,
                symlinks=True,
                ignore=shutil.ignore_patterns(".git"),
            )


SUBMODULE_REQUIRED_REPOS = {
    "lz4/lz4-java",
    "yawkat/lz4-java",
    "saghul/pycares",
    "luben/zstd-jni",
}

SUBMODULE_REQUIRED_CASES = {
    "C064",
}


def normalize_tarball(raw_tar, out_tar_gz, case_id, root=ROOT, repo=None, base_commit=None, git_mirror=None):
    with tempfile.TemporaryDirectory(prefix="vb-base-") as tmp:
        stage = Path(tmp) / "src"
        stage.mkdir()
        with tarfile.open(raw_tar, "r:*") as archive:
            members = [m for m in archive.getmembers() if m.name not in (".", "./")]
            if not members:
                raise ValueError("Downloaded archive is empty")
            tops = {Path(m.name).parts[0] for m in members}
            strip = next(iter(tops)) if len(tops) == 1 else None
            for member in members:
                rel = Path(member.name)
                if rel.is_absolute() or ".." in rel.parts:
                    raise ValueError(f"Unsafe archive path: {member.name}")
                if strip is not None:
                    if len(rel.parts) == 1:
                        continue
                    rel = Path(*rel.parts[1:])
                if not rel.parts or ".git" in rel.parts:
                    continue
                target = stage / rel
                if member.isdir():
                    target.mkdir(parents=True, exist_ok=True)
                elif member.isfile():
                    target.parent.mkdir(parents=True, exist_ok=True)
                    stream = archive.extractfile(member)
                    if stream is not None:
                        with stream, target.open("wb") as handle:
                            handle.write(stream.read())
                        if member.mode & 0o111:
                            target.chmod(0o755)
                elif member.issym():
                    link_target = Path(member.linkname)
                    if link_target.is_absolute():
                        continue
                    try:
                        resolved_link = (target.parent / link_target).resolve()
                        resolved_link.relative_to(stage.resolve())
                    except ValueError:
                        continue
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.symlink_to(member.linkname)

        if (
            (stage / ".gitmodules").is_file()
            and (repo in SUBMODULE_REQUIRED_REPOS or case_id in SUBMODULE_REQUIRED_CASES)
            and base_commit
        ):
            _populate_submodules_via_git(repo, base_commit, stage, git_mirror=git_mirror)

        prov_check = verify_base_provenance(case_id, stage, root=root)
        out_tar_gz.parent.mkdir(parents=True, exist_ok=True)
        with tarfile.open(out_tar_gz, "w:gz") as out_archive:
            for item in sorted(stage.rglob("*")):
                out_archive.add(
                    item, arcname=item.relative_to(stage).as_posix(), recursive=False
                )
    return prov_check


def fetch_base_source(case_id, destination, git_mirror=None, root=ROOT):
    row = load_case_row(case_id, root=root)
    repo = row["upstream_repo"]
    base_commit = row["base_commit"]
    out = destination.resolve()
    if out.exists():
        raise FileExistsError(f"Destination already exists: {out}")

    with tempfile.TemporaryDirectory(prefix="vb-fetch-base-") as tmp:
        raw_tar = Path(tmp) / "raw.tar.gz"
        if git_mirror is not None:
            subprocess.run(
                [
                    "git",
                    "-C",
                    str(git_mirror.resolve(strict=True)),
                    "archive",
                    "--format=tar.gz",
                    "-o",
                    str(raw_tar),
                    base_commit,
                ],
                check=True,
            )
        else:
            url = f"https://github.com/{repo}/archive/{base_commit}.tar.gz"
            urllib.request.urlretrieve(url, raw_tar)
        prov_check = normalize_tarball(
            raw_tar, out, case_id, root=root, repo=repo, base_commit=base_commit, git_mirror=git_mirror
        )

    return {
        "case_id": case_id,
        "upstream_repo": repo,
        "base_commit": base_commit,
        "output": str(out),
        "sha256": sha256_file(out),
        "provenance_check": prov_check,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("case")
    parser.add_argument("destination", type=Path, help="Output .tar.gz path")
    parser.add_argument(
        "--git-mirror",
        type=Path,
        help="Optional local git clone of upstream_repo (avoids network fetch)",
    )
    args = parser.parse_args()
    result = fetch_base_source(args.case, args.destination, git_mirror=args.git_mirror)
    print(json.dumps(result, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
