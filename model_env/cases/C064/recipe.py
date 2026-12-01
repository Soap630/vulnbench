from pathlib import Path


def generate(root, platform):
    methods = (root / "cranelift/codegen/src/machinst/vcode.rs").read_text()
    fixture = Path(__file__).with_name("Builder.rs").read_text()
    return {"component.rs": fixture + "\nimpl<I> Builder<I> {\n" + methods + "\n}\n"}
