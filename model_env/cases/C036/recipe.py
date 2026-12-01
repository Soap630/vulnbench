import json


def load(root, platform):
    path = root / "src-tauri/capabilities/default.json"
    return {"capability": json.loads(path.read_text())}
