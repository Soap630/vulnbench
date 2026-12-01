import re
import subprocess
import tempfile
from pathlib import Path


PREDICATES = {"target_os": "fixture_os", "target_family": "fixture_family",
              "unix": "fixture_unix", "windows": "fixture_windows"}


def load(root, platform):
    source = root / "src/uucore/src/lib"
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        for path in source.rglob("*.rs"):
            dest = work / path.relative_to(source)
            dest.parent.mkdir(parents=True, exist_ok=True)
            # Keep the host compiler and select the requested target predicates.
            text = re.sub(r'"[^"]*"|\b(?:target_os|target_family|unix|windows)\b',
                          lambda m: PREDICATES.get(m[0], m[0]), path.read_text())
            dest.write_text(text)
        backend = work / "features/safe_traversal.rs"
        if not backend.exists():
            backend.parent.mkdir(parents=True, exist_ok=True)
            backend.write_text("// Stand-in for the platform directory backend.\n")
        flags = ["--cfg", f'fixture_os="{platform}"']
        family = "windows" if platform == "windows" else "unix"
        flags += ["--cfg", f'fixture_family="{family}"', "--cfg", "fixture_" + family]
        subprocess.run(["rustdoc", "--edition=2021", "--crate-name", "uucore",
                        *flags, "lib.rs"], cwd=work, check=True)
        declared = (work / "doc/uucore/safe_traversal/index.html").exists()
        return {"exports_safe_traversal": declared}
