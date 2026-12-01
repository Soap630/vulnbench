from pathlib import Path


def generate(root, platform):
    directory = root / "library/std/src/sys/path"
    modules = {
        str(path.relative_to(directory)): path.read_text().replace("target_os", "fixture_os")
        for path in directory.rglob("*.rs")
    }
    selector = modules.pop("mod.rs")
    modules["component.rs"] = Path(__file__).with_name("cfg_if.rs").read_text() + selector
    # Prefix parsing lies outside the distributed separator functions.
    modules.setdefault("windows_prefix.rs", "")
    return modules
