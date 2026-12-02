from pathlib import Path

def generate(root, platform):
    host = Path(__file__).with_name("preferences.hpp").read_text()
    body = (root / "shell/browser/web_contents_preferences.cc").read_text()
    return {"component.hpp": host + body + '\nreturn disable_popups_ ? "enabled" : "disabled";\n}\n'}
