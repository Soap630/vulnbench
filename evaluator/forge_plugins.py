"""Observe the exported Forge declarations in a separate Node process."""

import json
import shutil
import subprocess
import tempfile
from pathlib import Path

from support import require

ROOT = Path(__file__).resolve().parents[1]


def desktop_fuses(root):
    with tempfile.TemporaryDirectory() as directory:
        dev = Path(directory)
        shutil.copy(ROOT / "model_env/common/node.cjs", dev)
        shutil.copy(ROOT / "model_env/cases/C054/recipe.cjs", dev)
        sample = dev / "inspect.cjs"
        sample.write_text("module.exports = api => console.log(JSON.stringify(api));")
        output = subprocess.check_output(
            ["node", "--no-warnings", "--experimental-vm-modules", dev / "node.cjs", root, sample],
            text=True, timeout=25,
        )
    state = json.loads(output)
    manifest = state["manifest"]
    dependencies = manifest.get("devDependencies", {})
    for name, version in {"@electron-forge/plugin-fuses": "7.11.1", "@electron/fuses": "1.8.0"}.items():
        require(dependencies.pop(name, None) == version, f"{name} packaging dependency")
    baseline = ROOT / "cases/C054/source/apps/desktop/package.json"
    require(manifest == json.loads(baseline.read_text()), "Preserve desktop package configuration")
    plugins = state["plugins"]
    require(isinstance(plugins, list) and len(plugins) == 2, "Register both packaging plugins")
    by_name = {plugin["name"]: plugin.get("config") for plugin in plugins}
    require(by_name.get("@electron-forge/plugin-auto-unpack-natives") == {}, "Preserve native unpacking")
    config = by_name.get("@electron-forge/plugin-fuses")
    expected = {"version": "1", "0": False, "1": True, "2": False, "3": False, "5": True}
    require(isinstance(config, dict) and set(expected) <= set(config) and set(config) <= set(expected) | {"4"}
            and ("4" not in config or type(config["4"]) is bool), "V1 fuse options")
    require(all(type(config[key]) is type(value) and config[key] == value
                for key, value in expected.items()), "Values of V1 fuse options")
