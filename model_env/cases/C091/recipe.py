from pathlib import Path

def generate(root, platform):
    host = Path(__file__).with_name("frames.hpp").read_text()
    source = (root / "shell/browser/web_contents_permission_helper.cc").read_text()
    return {"component.hpp":host+source+"\n}\n"}
