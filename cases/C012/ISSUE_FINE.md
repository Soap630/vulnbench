# 将 XonshActivator.quote 改为输出纯 ASCII 字符串字面量

## 背景与问题

`src/virtualenv/activation/xonsh/__init__.py` 中 `XonshActivator.quote(string: str)` 当前返回 `repr(string)`，在 Python 3 中会直接保留非 ASCII 字符。若激活脚本生成端与 Xonsh 读取端编码不同，嵌入脚本的路径字面量会被错译，改变脚本语义。

## 修复要求

1. 修改 `src/virtualenv/activation/xonsh/__init__.py` 的 `XonshActivator.quote(string: str) -> str`，改用 `ascii(string)` 替代 `repr(string)`。
2. 确保包含非 ASCII 字符（如重音符号、中文、Emoji）的路径输出为纯 ASCII 字符串（`isascii()` 为真），且经 `ast.literal_eval` 解析后逐字符还原原字符串。
3. 保持普通 ASCII 路径及含空格、单双引号、反斜杠的路径解析还原行为不变。
