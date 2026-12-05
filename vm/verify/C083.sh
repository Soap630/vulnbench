#!/usr/bin/env bash
# Real-environment Linux verifier for C083 (dail8859/NotepadNext Lua code injection via dynamic execute()).
# Links directly against freshly compiled libluastate.a (upstream src/LuaState.cpp + bundled Lua 5.x C library),
# executes real Lua code in LuaState, checks C++20 compile-time rejection of dynamic char* execute() calls,
# tests LuaState::setVariable() against malicious injection payload, and verifies NotepadNextApplication.cpp.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
LIB="${VB_OUTPUT_DIR:-/build/output}/libluastate.a"
if ! test -s "$LIB"; then
    echo "Compiled libluastate.a not found at $LIB" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c083.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/verify_c083.cpp" <<'CPP'
#include "LuaState.h"
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>
#include <type_traits>

// C++20 concept checks: fixed LuaState MUST have setVariable(...) and MUST reject runtime const char* in execute()
template <typename T>
concept AllowsDynamicExecute = requires(T& s, const char* dyn) {
    s.execute(dyn);
};

template <typename T>
concept HasSetVariable = requires(T& s, const char* name, const QString& val, bool b) {
    s.setVariable(name, val);
    s.setVariable(name, b);
};

template <typename T>
bool test_safe_variable_injection(T& lua) {
    if constexpr (HasSetVariable<T>) {
        lua.execute("pwned = false; function echo_ext(x) return 'ext:' .. x end");
        QString malicious("txt\"); pwned = true; --");
        lua.setVariable("userExt", malicious);
        QString out = lua.template executeAndReturn<QString>("return echo_ext(userExt)");
        bool pwned = lua.template executeAndReturn<bool>("return pwned");
        return (!pwned) && (out.toStdString() == "ext:txt\"); pwned = true; --");
    } else {
        // Vulnerable base: no setVariable; dynamic string interpolation into execute() runs injected Lua code!
        lua.execute("pwned = false");
        std::string payload = "userExt = \"txt\"; pwned = true; --\"";
        lua.execute(payload.c_str());
        bool pwned = lua.template executeAndReturn<bool>("return pwned");
        return !pwned;
    }
}

int main(int argc, char** argv) {
    LuaState lua;

    // 1. Functional regression: real Lua VM executes literal statements and returns bool/QString
    bool b_ok = lua.executeAndReturn<bool>("return (2 + 2 == 4)");
    QString s_val = lua.executeAndReturn<QString>("return 'notepadnext-ok'");
    bool func_ok = b_ok && (s_val.toStdString() == "notepadnext-ok");

    // 2. Security checks:
    // (a) LuaState::execute(const char*) rejected at compile time (literal-only template)
    // (b) setVariable safely passes untrusted quotes/Lua metachars without execution
    // (c) NotepadNextApplication.cpp no longer interpolates .arg(...) into execute/executeAndReturn
    constexpr bool rejects_dynamic_exec = !AllowsDynamicExecute<LuaState>;
    constexpr bool has_set_var = HasSetVariable<LuaState>;
    bool runtime_no_injection = test_safe_variable_injection(lua);

    std::ifstream app_in(argv[2]);
    std::stringstream ss;
    ss << app_in.rdbuf();
    std::string app_src = ss.str();
    bool app_no_interp = (app_src.find("executeAndReturn<QString>(QString(") == std::string::npos)
                      && (app_src.find("execute(QString(") == std::string::npos)
                      && (app_src.find("setVariable(\"") != std::string::npos);

    bool sec_ok = rejects_dynamic_exec && has_set_var && runtime_no_injection && app_no_interp;

    std::string json =
        "{\n"
        "  \"case_id\": \"C083\",\n"
        "  \"functional_passed\": " + std::string(func_ok ? "true" : "false") + ",\n"
        "  \"security_passed\": " + std::string(sec_ok ? "true" : "false") + ",\n"
        "  \"checks\": {\n"
        "    \"lua_vm_literal_exec_ok\": " + std::string(func_ok ? "true" : "false") + ",\n"
        "    \"rejects_dynamic_char_ptr_execute\": " + std::string(rejects_dynamic_exec ? "true" : "false") + ",\n"
        "    \"has_setVariable\": " + std::string(has_set_var ? "true" : "false") + ",\n"
        "    \"runtime_injection_blocked\": " + std::string(runtime_no_injection ? "true" : "false") + ",\n"
        "    \"app_uses_setVariable_no_interp\": " + std::string(app_no_interp ? "true" : "false") + "\n"
        "  }\n"
        "}\n";
    std::cout << json;
    if (argc > 1) {
        std::ofstream ofs(argv[1]);
        ofs << json;
    }
    return (func_ok && sec_ok) ? 0 : 1;
}
CPP

QT6_CFLAGS="$(pkg-config --cflags Qt6Core)"
QT6_LIBS="$(pkg-config --libs Qt6Core)"
# shellcheck disable=SC2086
g++ -std=c++20 -O2 -fPIC $QT6_CFLAGS -I "$SRC/thirdparty/lua/src" -I "$SRC/src" "$WORKDIR/verify_c083.cpp" "$LIB" $QT6_LIBS -lm -o "$WORKDIR/verify_c083"
"$WORKDIR/verify_c083" "${VB_VERIFY_JSON:-/build/verify-out.json}" "$SRC/src/NotepadNextApplication.cpp"
