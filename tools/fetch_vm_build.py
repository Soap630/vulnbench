"""Download the pinned release inputs for one fixed-source guest build."""

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import tarfile
import tempfile
import urllib.request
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


def ensure_release_checkout(release, checkout):
    """Clone (or reuse) the immutable LFS asset tag without smudging all blobs."""
    checkout = Path(checkout)
    if not (checkout / ".git").is_dir():
        checkout.parent.mkdir(parents=True, exist_ok=True)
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
    return checkout


def fetch_assets(release, names, checkout):
    """Fetch only the requested LFS objects from the immutable asset revision."""
    checkout = ensure_release_checkout(release, checkout)
    missing = [
        name for name, checksum in names.items()
        if not (checkout / "assets" / name).is_file()
        or sha256(checkout / "assets" / name) != checksum
    ]
    if missing:
        includes = ",".join("assets/" + name for name in missing)
        subprocess.run(["git", "lfs", "pull", "--include", includes, "--exclude", "", "origin"],
                       cwd=checkout, check=True)
    for name, checksum in names.items():
        if sha256(checkout / "assets" / name) != checksum:
            raise ValueError(f"Downloaded asset checksum mismatch for {name}")


def fetch_https_asset(case_asset, cache_dir):
    """Download a direct HTTPS GitHub Release asset and verify its SHA-256 checksum."""
    cache_dir = Path(cache_dir)
    cache_dir.mkdir(parents=True, exist_ok=True)
    archive = cache_dir / case_asset["name"]
    expected = case_asset["sha256"]
    if archive.is_file() and sha256(archive) == expected:
        return archive
    tmp_path = archive.with_suffix(archive.suffix + ".part")
    try:
        with urllib.request.urlopen(case_asset["url"], timeout=120) as resp, tmp_path.open("wb") as handle:
            shutil.copyfileobj(resp, handle)
        if sha256(tmp_path) != expected:
            raise ValueError(f"Downloaded asset checksum mismatch for {case_asset['name']}")
        tmp_path.replace(archive)
    except Exception:
        if tmp_path.exists():
            tmp_path.unlink()
        raise
    return archive


def resolve_release(assets, tag=None):
    """Resolve tag metadata from vm/build/release.json (supports multi-tag releases)."""
    if not tag or tag == assets.get("tag"):
        return {
            "tag": assets["tag"],
            "repository": assets["repository"],
            "asset_commit": assets["asset_commit"],
        }
    releases = assets.get("releases") or {}
    if tag not in releases:
        raise ValueError(f"Unknown release tag {tag!r} in vm/build/release.json")
    return releases[tag]


def _tag_checkout_dir(release_checkout, work, tag, default_tag):
    if release_checkout is None:
        return work / f"release-{tag}"
    base = Path(release_checkout).resolve()
    # Backward-compatible: if base is already a legacy single-tag git clone matching this tag, reuse it.
    if tag == default_tag and (base / ".git").is_dir():
        return base
    return base / tag


def fetch_case(case_id, destination, deps_only=False, release_checkout=None, root=ROOT):
    """Download and verify pinned release assets for one case into a new directory."""
    manifest = json.loads((root / "cases" / case_id / "vm/manifest.json").read_text())
    case_asset = (
        manifest.get("dual_release_asset")
        if deps_only and manifest.get("dual_release_asset")
        else manifest.get("release_asset")
    )
    if not case_asset:
        raise ValueError(f"Case {case_id} has no published release_asset in manifest.json")
    assets = json.loads((root / "vm/build/release.json").read_text())
    default_tag = assets["tag"]
    asset_release = resolve_release(assets, case_asset.get("tag"))
    guest_release = resolve_release(assets, default_tag)
    target = Path(destination).resolve()
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists():
        raise FileExistsError(f"Destination already exists: {target}")
    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        work = Path(tmp)
        data = work / "inputs"
        data.mkdir()
        image = manifest["image"]

        guest_checkout = None
        if case_asset.get("url"):
            dl_cache = (
                Path(release_checkout).resolve() / "downloads"
                if release_checkout is not None
                else (work / "downloads")
            )
            archive = fetch_https_asset(case_asset, dl_cache)
        else:
            asset_checkout = _tag_checkout_dir(
                release_checkout, work, asset_release["tag"], default_tag
            )
            names = {case_asset["name"]: case_asset["sha256"]}
            if not deps_only and asset_release["tag"] == guest_release["tag"]:
                for key in ("kernel", "rootfs", "initrd"):
                    if key in image:
                        entry = assets["guest_files"][image[key]]
                        names[entry["asset"]] = entry["sha256"]
                guest_checkout = asset_checkout
            fetch_assets(asset_release, names, asset_checkout)
            archive = asset_checkout / "assets" / case_asset["name"]

        if not deps_only and guest_checkout is None:
            guest_names = {}
            for key in ("kernel", "rootfs", "initrd"):
                if key in image:
                    entry = assets["guest_files"][image[key]]
                    guest_names[entry["asset"]] = entry["sha256"]
            if guest_names:
                guest_checkout = _tag_checkout_dir(
                    release_checkout, work, guest_release["tag"], default_tag
                )
                fetch_assets(guest_release, guest_names, guest_checkout)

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
        if not deps_only and guest_checkout is not None:
            for key in ("kernel", "rootfs", "initrd"):
                if key not in image:
                    continue
                name = image[key]
                entry = assets["guest_files"][name]
                dist = guest_checkout / "assets" / entry["asset"]
                dst = data / name
                if dist.suffix == ".zst":
                    subprocess.run(["zstd", "-dq", "--sparse", str(dist), "-o", str(dst)], check=True)
                else:
                    if release_checkout is not None:
                        shutil.copyfile(dist, dst)
                    else:
                        dist.replace(dst)
                if sha256(dst) != image[key + "_sha256"]:
                    raise ValueError(f"Image checksum mismatch for {name}")
                if key == "kernel":
                    dst.chmod(0o755)
        data.rename(target)
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("case", choices=sorted(json.loads((ROOT / "vm/build/recipes.json").read_text())))
    parser.add_argument("destination", type=Path, help="New directory for this case")
    parser.add_argument(
        "--deps-only",
        action="store_true",
        help="Only download and unpack the case archive (skip UML/QEMU kernel/rootfs images; ideal for Docker backend)",
    )
    parser.add_argument(
        "--release-checkout",
        type=Path,
        help="Optional persistent directory to cache the shallow LFS asset checkout across multiple cases",
    )
    args = parser.parse_args()
    try:
        target = fetch_case(
            args.case,
            args.destination,
            deps_only=args.deps_only,
            release_checkout=args.release_checkout,
        )
    except FileExistsError:
        parser.error("Destination already exists")
    print(target)


if __name__ == "__main__":
    main()
