from pathlib import Path

def generate(root, platform):
    host = Path(__file__).with_name("directory.rs").read_text()
    source = (root / "crates/wasi/src/filesystem.rs").read_text()
    return {"component.rs":host + source + "\n}"}
