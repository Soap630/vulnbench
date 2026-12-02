import re
from pathlib import Path


def generate(root, platform):
    source = (root / "shell/common/node_bindings.cc").read_text()
    # The distributed slice contains free functions followed by option assignments.
    assignment = re.search(r"(?m)^[ \t]*is\s*\.\s*\w+\s*=", source)
    if assignment is None:
        raise ValueError("Expected a settings assignment after the callback definitions")
    start = assignment.start()
    fixture = Path(__file__).with_name("Fixture.hpp").read_text()
    return {"component.hpp": fixture + "\n" + source[:start] +
            "\nvoid configure(Settings& is) {\n" + source[start:] + "\n}\n"}
