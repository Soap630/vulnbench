def generate(root, platform):
    folder = root / "shell/browser"
    shared = (folder / "browser.cc").read_text().split("\n",1)[1]
    guards = (folder / "browser_win.cc").read_text().strip().split("\n\n")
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
