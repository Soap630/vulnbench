#pragma once
#include <map>
#include <string>
#include <vector>

struct QString {
    std::string value;
    QString(const char* input) : value(input) {}
    QString(std::string input) : value(input) {}
    QString arg(const QString& input) const {
        auto result = value;
        auto at = result.find("%1");
        if (at != std::string::npos) result.replace(at, 2, input.value);
        return result;
    }
    QString toLatin1() const { return *this; }
    QString toUtf8() const { return *this; }
    const char* constData() const { return value.c_str(); }
};
struct lua_State {
    std::string top;
    std::map<std::string, std::string> globals;
    std::vector<std::string> queries;
};
inline void lua_pushstring(lua_State* state, const char* value) { state->top = value; }
inline void lua_pushboolean(lua_State* state, int value) { state->top = value ? "true" : "false"; }
inline void lua_setglobal(lua_State* state, const char* name) { state->globals[name] = state->top; }
inline void lua_close(lua_State*) {}
#define Q_NULLPTR nullptr
#define Q_FUNC_INFO ""
inline void qInfo(const char*) {}
