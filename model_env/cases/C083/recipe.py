from pathlib import Path

def generate(root, platform):
    sources = root / "src"
    host = Path(__file__).with_name("host.hpp").read_text()
    declarations = (sources / "LuaState.h").read_text()
    bindings = (sources / "LuaState.cpp").read_text()
    lookup = (sources / "NotepadNextApplication.cpp").read_text()
    component = host + "\nclass LuaState { public:\nlua_State* L;\n" + declarations + """
    template<typename T> T executeAndReturn(const char* statement) {
        L->queries.emplace_back(statement);
        return T("recorded");
    }
};
struct NotepadNextApplication {
    LuaState* state;
    LuaState* getLuaState() const { return state; }
    QString detectLanguageFromExtension(const QString& extension) const;
};
""" + bindings + "\n" + lookup
    return {"component.hpp": component}
