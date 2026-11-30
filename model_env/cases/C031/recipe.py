from pathlib import Path
from component import source


def generate(root, platform):
    host = Path(__file__).with_name("host.hpp").read_text()
    return {
        "component.hpp": host
        + "\nnamespace wasmtime {\n"
        + source(root, "val.hh")
        + "\n}\n"
    }
