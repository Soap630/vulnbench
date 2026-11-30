import json
from component import find


def load(root, platform):
    config = json.loads(find(root, "tauri.conf.json").read_text())
    return {"config": config}
