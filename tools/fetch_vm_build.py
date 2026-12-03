"""Download the pinned release inputs for one fixed-source guest build."""

import argparse
import hashlib
import json
import shutil
import subprocess
import tarfile
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def fetch(url, expected, target):
    with urllib.request.urlopen(url, timeout=180) as response, target.open("xb") as output:
        shutil.copyfileobj(response, output)
    if sha256(target) != expected:
        raise ValueError(f"Download checksum mismatch for {target.name}")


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
        archive = work / case_asset["name"]
        fetch(assets["download_base"] + "/" + archive.name, case_asset["sha256"], archive)
        with tarfile.open(archive) as contents:
            for member in contents:
                if not member.isfile():
                    raise ValueError(f"Unexpected archive member {member.name}")
                contents.extract(member, data, filter="data")
        image = manifest["image"]
        for key in ("kernel", "rootfs", "initrd"):
            if key not in image:
                continue
            name = image[key]
            entry = assets["guest_files"][name]
            dist = work / entry["asset"]
            fetch(assets["download_base"] + "/" + dist.name, entry["sha256"], dist)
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
