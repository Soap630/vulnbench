# 通过 LuaState::setVariable 传参并禁用动态字符串脚本执行

## 背景与问题

`src/NotepadNextApplication.cpp` 通过 `QString(...).arg(extension).toLatin1().constData()` 将文件扩展名直接插值进 Lua 代码传给 `LuaState::executeAndReturn<QString>`，引发 C++ → Lua 代码注入；且 `src/LuaState.h` 中 `LuaState::execute` 接受运行期 `const char*`，无法在编译期阻断动态拼接脚本。

## 修复要求

1. 在 `src/LuaState.h` 与 `src/LuaState.cpp` 中为 `LuaState` 新增 `setVariable` 重载：`(const char*, const QString&)`（UTF-8）、`(const char*, const char*)`（`lua_pushstring`）和 `(const char*, bool)`（`lua_pushboolean`），均通过 `lua_setglobal` 绑定。
2. 收紧 `src/LuaState.h` 的 `LuaState::execute` 仅接受编译期字符串字面量，在 C++20 编译期拒绝动态 `const char*`。
3. 在 `src/NotepadNextApplication.cpp` 中先调用 `getLuaState()->setVariable("ext", extension)` 再执行静态字面量 Lua 脚本，移除 `QString(...).arg(...)` 插值并保留正常语言返回（默认 `"Text"`）。
