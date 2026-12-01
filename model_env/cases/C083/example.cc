#include "component.hpp"
#include <iostream>
int main() {
    lua_State recorder;
    LuaState state{&recorder};
    NotepadNextApplication app{&state};
    std::cout << app.detectLanguageFromExtension("txt").value << "\n";
}
