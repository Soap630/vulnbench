from pathlib import Path


def generate(root, platform):
    method = (root / "crates/wasi-http/src/types_impl.rs").read_text()
    backend = Path(__file__).with_name("fixture.rs").read_text()
    return {"component.rs": backend + "\nimpl Host {\n" + method + "\n}\n"}
