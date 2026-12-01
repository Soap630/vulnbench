import json


def load(root, platform):
    path = root / "frontend/src-tauri/tauri.conf.json"
    return {"config": json.loads(path.read_text())}
