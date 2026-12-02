#pragma once
#include <codecvt>
#include <locale>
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
    QString toLatin1() const {
        std::wstring_convert<std::codecvt_utf8<char32_t>, char32_t> utf8;
        std::string bytes;
        for (char32_t ch : utf8.from_bytes(value))
            bytes.push_back(ch <= 255 ? static_cast<char>(ch) : '?');
        return bytes;
    }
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
