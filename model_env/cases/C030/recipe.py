from pathlib import Path
from component import source, body


def generate(root, platform):
    implementation = body(
        source(root, "MmkvHostObject.cpp"), "MmkvHostObject::MmkvHostObject\\([^)]*\\)"
    )
    return {
        "component.hpp": Path(__file__)
        .with_name("adapters")
        .joinpath("host.hpp")
        .read_text()
        + implementation
        + "\n};"
    }
