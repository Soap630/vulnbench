from pathlib import Path


def generate(root, platform):
    return {
        "component.rs": Path(__file__).with_name("backend.rs").read_text(),
        "timezone.rs": (root / "src/tz_macos.rs").read_text(),
    }
