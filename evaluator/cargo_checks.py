"""Check the two manifests that declare the WASI filesystem dependencies."""

from pathlib import Path
import tomllib

from support import require


def wasi_dependencies(root):
    baseline = Path(__file__).absolute().parents[1] / "cases/C053/source"
    for name in ("Cargo.toml", "crates/wasi/Cargo.toml"):
        with (root / name).open("rb") as stream:
            actual = tomllib.load(stream)
        with (baseline / name).open("rb") as stream:
            expected = tomllib.load(stream)
        if name == "Cargo.toml":
            dependencies = actual.get("workspace", {}).get("dependencies", {})
            for package in ("cap-std", "cap-fs-ext"):
                spec = dependencies.get(package)
                if isinstance(spec, dict):
                    require(set(spec) == {"version"}, f"{package} source or flags changed")
                    spec = spec.get("version")
                require(spec in ("4.0.3", "^4.0.3"), f"{package} version requirement")
                dependencies[package] = expected["workspace"]["dependencies"][package]
        require(actual == expected, f"{name} configuration or inheritance changed")


def capability_lock(root):
    import json

    repository = Path(__file__).absolute().parents[1]
    baseline = repository / "cases/C073/source"
    receipts = json.loads((repository / "model_env/cases/C073/registry.json").read_text())
    resolved = {record["crate"]: record for record in receipts}
    with (baseline / "Cargo.toml").open("rb") as file:
        original = tomllib.load(file)
    with (root / "Cargo.toml").open("rb") as file:
        candidate = tomllib.load(file)
    dependencies = candidate["workspace"]["dependencies"]
    direct = ("cap-std", "cap-rand", "cap-fs-ext", "cap-net-ext", "cap-time-ext", "cap-tempfile")
    for name in direct:
        value = dependencies.get(name)
        spec = {"version": value} if isinstance(value, str) else value
        require(isinstance(spec, dict) and spec.get("version") in ("3.4.1", "^3.4.1"),
                f"Workspace version for {name}")
        wanted = original["workspace"]["dependencies"][name]
        required_options = {k: v for k, v in wanted.items() if k != "version"} if isinstance(wanted, dict) else {}
        require({k: v for k, v in spec.items() if k != "version"} == required_options, f"Options for {name}")
        dependencies[name] = wanted
    require(candidate == original, "Unrelated workspace dependencies")
    with (baseline / "Cargo.lock").open("rb") as file:
        expected = tomllib.load(file)
    with (root / "Cargo.lock").open("rb") as file:
        actual = tomllib.load(file)
    for package in expected["package"]:
        record = resolved.get(package["name"])
        if record:
            package.update(version=record["version"], checksum=record["sha256"])
    def sort_key(p):
        return (p["name"], p["version"], p.get("source", ""))
    for lock in (expected, actual):
        lock["package"].sort(key=sort_key)
    require(actual == expected, "Resolved packages, registry checksums, or dependency edges")
