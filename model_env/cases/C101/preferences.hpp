#include <string>
#include <vector>
namespace options { const char* const kCustomArgs = "additionalArguments"; }
struct Profile {
    std::string reads;
    std::vector<std::string> args{"Agenda", "", "Notes"}, switches{"Calendar"};
    bool popups = true;
    void Get(std::string key, std::vector<std::string>* out) {
        reads += key + "|";
        *out = key == options::kCustomArgs ? args : switches;
    }
    void Get(std::string key, bool* out) { reads += key + "|"; *out = popups; }
};
struct Recorder {
    std::string events;
    void AppendArg(std::string value) { events += "arg:" + value + "|"; }
    void AppendSwitch(std::string value) { events += "switch:" + value + "|"; }
};
inline std::string collect(Profile& web_preferences, Recorder* command_line) {
    std::vector<std::string> custom_args_, custom_switches_;
    bool disable_popups_ = false;
