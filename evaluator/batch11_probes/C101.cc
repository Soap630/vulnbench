#include "result.hpp"
#include "component.hpp"
#include <algorithm>
#include <iostream>
#include <sstream>

int main() {
    for (bool enabled : {true, false}) {
        Profile profile;
        Recorder child;
        profile.popups = enabled;
        if (!enabled) {
            profile.args = {"", "Appointment", ""};
            profile.switches = {"Other"};
        }
        probe_output << collect(profile, &child) << "\n";
        std::istringstream input(profile.reads);
        std::vector<std::string> keys;
        for (std::string key; std::getline(input, key, '|');) keys.push_back(key);
        std::sort(keys.begin(), keys.end());
        for (const auto& key : keys) probe_output << key << "|";
        probe_output << "\n" << child.events << "\n";
    }
}
