from pathlib import Path


def generate(root, platform):
    # Bind the process query to fixture data. Compare Apple's actual attribute
    # arguments at the Security interface rather than simulating a macOS process.
    host = Path(__file__).with_name("host.hpp").read_text()
    implementation = (root / "shell/common/mac/codesign_util.cc").read_text()
    startup = (root / "shell/app/node_main.cc").read_text()
    text = f"{host}\n#define getppid fixture_parent_pid\n{implementation}\n"
    text += "inline void check_parent() { auto os_env = std::make_unique<int>(0);\n" + startup + "\n}\n#undef getppid\n"
    return {"component.hpp": text}
