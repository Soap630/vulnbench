import re


def generate(root, platform):
    folder = root / "shell/browser"
    shared = re.sub(r"^\s*Browser\s*\*\s*Browser::Get\(\)\s*\{", "", (folder / "browser.cc").read_text(), count=1, flags=re.M)
    guards = re.split(r"(?<=;)\s*\n(?=[ \t]*if\s*\()", (folder / "browser_win.cc").read_text().strip())
    if len(guards) != 3:
        raise ValueError("Expected three protocol registration, query and removal guards")
    header = """#include <string>
#include <sstream>
namespace base {
inline bool IsAsciiAlpha(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
inline bool IsAsciiDigit(char c) { return c >= '0' && c <= '9'; }
}
#define LOG(level) std::ostringstream()
struct Browser { static bool IsValidProtocolScheme(const std::string&);
"""
    for i, guard in enumerate(guards):
        header += "static bool route"+str(i)+"(const std::string& protocol) {\n"+guard+"\nreturn true;\n}\n"
    return {"component.hpp": header + "};\n" + shared}
