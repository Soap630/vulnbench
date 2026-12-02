from pathlib import Path

def generate(root, platform):
    header = Path(__file__).with_name("geometry.hpp").read_text()
    fragment = (root / "shell/browser/electron_autofill_driver.cc").read_text()
    return {"component.hpp":header+fragment+"\nresult=popup_bounds;\n}\n"}
