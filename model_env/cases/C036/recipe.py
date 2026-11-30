from pathlib import Path
from component import find


def generate(root, platform):
    fixture = Path(__file__).with_name("foundation.rs").read_text()
    source = find(root, "tz_macos.rs").read_text()
    return {"component.rs": fixture + "\n" + source}
