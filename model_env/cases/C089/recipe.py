def generate(root, platform):
    source = (root / "shell/browser/api/electron_api_web_contents.cc").read_text()
    return {"component.hpp": """#include <cstdint>
enum SandboxFlags { kNone = 0, kPopups = 1, kPropagatesToAuxiliaryBrowsingContexts = 2 };
namespace blink::mojom { enum class ConsoleMessageLevel { kError }; }
struct Frame {
    bool child;
    SandboxFlags flags;
    Frame* GetParent() { return child ? this : nullptr; }
    SandboxFlags active_sandbox_flags() { return flags; }
    void AddMessageToConsole(blink::mojom::ConsoleMessageLevel, const char*) {}
};
inline const char* check(Frame* initiator, SandboxFlags& inherited_sandbox_flags) {
""" + source + "\nreturn \"opened\";\n}\n"}
