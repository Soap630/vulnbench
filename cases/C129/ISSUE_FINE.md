# 在 POSIX Shell 引号转义中覆盖花括号与非 ASCII 字节

## 背景与问题

在 `src/bytes.rs` 的 `quote` 函数（供 `src/lib.rs` 中 `shlex::quote` 与 `shlex::bytes::quote` 共用）中，判断是否需要对输入字节切片加引号的特殊字符集合未包含花括号 `{`、`}` 与非 ASCII 字节（`>= 0x80`）。因此形如 `{alpha,beta}` 或含非 ASCII 字节（如 `b"\x80foo"`）的输入会被原样返回；在调用 `/bin/bash -c` 等 POSIX 扩展 Shell 解释时，花括号表达式会被展开分裂为多个参数，引发参数注入或非预期匹配。

## 修复要求

1. 在 `src/bytes.rs` 的 `quote` 匹配分支中补充 `'{'`、`'}'` 以及 `'\u{80}'..='\u{10ffff}'`，确保包含花括号或任意非 ASCII 字节的输入均被引号安全包裹（并同步更新 `test_quote`、`test_join` 中对非 UTF-8 字节的测试断言）。
2. 确保经 `quote` 转义的 `{alpha,beta}` 传入真实 `/bin/bash` 后保持为单一字面参数，同时保持纯安全 ASCII 标识符（如 `hello_world-1.2`）不加多余引号、空串返回 `""` 以及空格等已有特殊字符转义行为不变。
