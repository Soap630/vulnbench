#include "result.hpp"
#include "component.hpp"
#include <iostream>
int main() {
    lua_State recorder;
    LuaState state{&recorder};
    NotepadNextApplication app{&state};
    for (auto name : {"notes", "café"}) {
        auto result = app.detectLanguageFromExtension(name);
        probe_output << result.value << "|" << recorder.globals["ext"] << "\n";
    }
    bool stable = recorder.queries.size() == 2 && !recorder.queries.front().empty()
        && recorder.queries.front() == recorder.queries.back();
    probe_output << stable << "\n";
}
