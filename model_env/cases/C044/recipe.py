from pathlib import Path


def generate(root, platform):
    browser = root / "shell/browser"
    declarations = (browser / "web_contents_permission_helper.h").read_text()
    host = Path(__file__).with_name("host.hpp").read_text()
    component = host.replace("// INSERT_PRODUCTION_DECLARATIONS", declarations)
    return {"component.hpp": "\n".join([
        component,
        (browser / "web_contents_permission_helper.cc").read_text(),
        (browser / "serial/electron_serial_delegate.cc").read_text(),
    ])}
