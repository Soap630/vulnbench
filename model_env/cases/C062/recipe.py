from pathlib import Path


def generate(root, platform):
    source = (root / "shell/common/node_bindings.cc").read_text()
    # The distributed slice contains free functions followed by option assignments.
    start = source.index("is.allow_wasm_code_generation_callback")
    fixture = Path(__file__).with_name("Fixture.hpp").read_text()
    return {"component.hpp": fixture + "\n" + source[:start] +
            "\nvoid configure(Settings& is) {\n" + source[start:] + "\n}\n"}
