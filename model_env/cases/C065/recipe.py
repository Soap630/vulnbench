from pathlib import Path


def generate(root, platform):
    production = (root / "Libraries/LibWeb/WebAssembly/WebAssembly.cpp").read_text()
    fixture = Path(__file__).with_name("Fixture.hpp").read_text()
    return {"component.hpp": fixture + "\n" + production}
