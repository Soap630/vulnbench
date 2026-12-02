from pathlib import Path

def generate(root, platform):
    host = Path(__file__).with_name("redirect.hpp").read_text()
    body = (root / "shell/common/api/electron_api_url_loader.cc").read_text()
    return {"component.hpp": host + body + '\nevents += "restart|";\n}\n};\n'}
