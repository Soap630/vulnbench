import json


def load(root, platform):
    with (root / "packages/desktop-electron/package.json").open() as stream:
        manifest = json.load(stream)
    return {"manifest": manifest}
