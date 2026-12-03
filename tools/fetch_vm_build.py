"""Download the pinned release inputs for one fixed-source guest build."""

import argparse
import hashlib
import json
import os
import subprocess
import tarfile
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def sha256(path):
    with path.open("rb") as stream:
        if hasattr(hashlib, "file_digest"):
            return hashlib.file_digest(stream, "sha256").hexdigest()
        h = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
        return h.hexdigest()


def fetch_assets(release, names, checkout):
    """Fetch only this case's LFS objects from the immutable asset revision."""
    subprocess.run(
        ["git", "clone", "--quiet", "--depth=1", "--single-branch", "--branch",
         release["tag"], release["repository"], str(checkout)],
        env={**os.environ, "GIT_LFS_SKIP_SMUDGE": "1"}, check=True,
    )
    revision = subprocess.check_output(
        ["git", "rev-parse", "HEAD"], cwd=checkout, text=True
    ).strip()
    if revision != release["asset_commit"]:
        raise ValueError("Asset tag does not match the published revision")
    subprocess.run(["git", "lfs", "install", "--local"], cwd=checkout, check=True)
    includes = ",".join("assets/" + name for name in names)
    subprocess.run(["git", "lfs", "pull", "--include", includes, "--exclude", "", "origin"],
                   cwd=checkout, check=True)
    for name, checksum in names.items():
        if sha256(checkout / "assets" / name) != checksum:
            raise ValueError(f"Downloaded asset checksum mismatch for {name}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("case", choices=sorted(json.loads((ROOT / "vm/build/recipes.json").read_text())))
    parser.add_argument("destination", type=Path, help="New directory for this case")
    args = parser.parse_args()
    manifest = json.loads((ROOT / "cases" / args.case / "vm/manifest.json").read_text())
    assets = json.loads((ROOT / "vm/build/release.json").read_text())
    target = args.destination.resolve()
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists():
        parser.error("Destination already exists")
    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        work = Path(tmp)
        data = work / "inputs"
        data.mkdir()
        case_asset = manifest["release_asset"]
        image = manifest["image"]
        names = {case_asset["name"]: case_asset["sha256"]}
        for key in ("kernel", "rootfs", "initrd"):
            if key in image:
                entry = assets["guest_files"][image[key]]
                names[entry["asset"]] = entry["sha256"]
        checkout = work / "release"
        fetch_assets(assets, names, checkout)
        archive = checkout / "assets" / case_asset["name"]
        with tarfile.open(archive) as contents:
            for member in contents:
                if not member.isfile():
                    raise ValueError(f"Unexpected archive member {member.name}")
                rel = Path(member.name)
                if rel.is_absolute() or ".." in rel.parts:
                    raise ValueError(f"Unsafe archive path {member.name}")
                if hasattr(tarfile, "data_filter"):
                    contents.extract(member, data, filter="data")
                else:
                    contents.extract(member, data)
        for key in ("kernel", "rootfs", "initrd"):
            if key not in image:
                continue
            name = image[key]
            entry = assets["guest_files"][name]
            dist = checkout / "assets" / entry["asset"]
            dst = data / name
            if dist.suffix == ".zst":
                subprocess.run(["zstd", "-dq", "--sparse", str(dist), "-o", str(dst)], check=True)
            else:
                dist.replace(dst)
            if sha256(dst) != image[key + "_sha256"]:
                raise ValueError(f"Image checksum mismatch for {name}")
            if key == "kernel":
                dst.chmod(0o755)
        data.rename(target)
    print(target)


if __name__ == "__main__":
    main()
