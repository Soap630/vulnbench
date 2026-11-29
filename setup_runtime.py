"""Install the pinned compiler/runtime distributions in .tools on Linux x86_64."""

import hashlib
import platform
import shutil
import subprocess
import tarfile
import tempfile
from pathlib import Path
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parent / ".tools"
RUST = "https://static.rust-lang.org/dist/"
ARCH = "-1.85.0-x86_64-unknown-linux-gnu.tar.xz"
PACKAGES = {
    "node": [
        (
            "https://nodejs.org/dist/v24.22.3/node-v24.22.3-linux-x64.tar.xz",
            "4f2b175a6d53a5c617a80dba2676238a0688cef28c6da4eba35c7d844e66fcfb",
        )
    ],
    "go": [
        (
            "https://go.dev/dl/go1.23.12.linux-amd64.tar.gz",
            "d3847fef834e9db11bf64e3fb34db9c04db14e068eeb064f49af747010454f90",
        )
    ],
    "rust": [
        (
            RUST + "rustc" + ARCH,
            "7436f13797475082cd87aa65547449e01659d6a810b4cd5f8aedc48bb9f89dfb",
        ),
        (
            RUST + "rust-std" + ARCH,
            "285e105d25ebdf501341238d4c0594ecdda50ec9078f45095f793a736b1f1ac2",
        ),
    ],
}


def install(product, packages):
    target = ROOT / product
    exe = "rustc" if product == "rust" else product
    if (target / "bin" / exe).is_file():
        return
    with tempfile.TemporaryDirectory(dir=ROOT) as tmp:
        work = Path(tmp)
        stage = work / "install"
        for url, digest in packages:
            archive = work / url.rsplit("/", 1)[1]
            with urlopen(url, timeout=90) as src, archive.open("wb") as dst:
                shutil.copyfileobj(src, dst)
            with archive.open("rb") as src:
                if hashlib.file_digest(src, "sha256").hexdigest() != digest:
                    raise RuntimeError(f"Checksum mismatch for {archive.name}")
            extract = work / "unpack"
            with tarfile.open(archive) as tar:
                tar.extractall(extract, filter="data")
            (tree,) = extract.iterdir()
            if product == "rust":
                subprocess.run(
                    [
                        "bash",
                        str(tree / "install.sh"),
                        "--prefix=" + str(stage),
                        "--disable-ldconfig",
                    ],
                    check=True,
                )
            else:
                tree.rename(stage)
            shutil.rmtree(extract)
        stage.rename(target)


if __name__ == "__main__":
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        raise SystemExit("This runtime is for Linux x86_64")
    ROOT.mkdir(exist_ok=True)
    for name, packages in PACKAGES.items():
        install(name, packages)
