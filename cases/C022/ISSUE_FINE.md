# 在 nltk/internals.py 中校验单次 java() 选项并收紧 JVM 白名单

## 背景与问题

`nltk/internals.py` 中 `java()` 对单次 `options` 未调用 `_validate_java_options()`，使 `-javaagent`、`@argfile` 等标志直达子进程；同时 `_SAFE_JVM_PREFIXES` 与 `_validate_java_options()` 放行了 `-XX:`（如 `-XX:OnError=<cmd>`）和 `-D` 系统属性，可导致参数注入与代码执行。

## 修复要求

1. 收紧 `_validate_java_options(options)` 白名单：移除 `-xx:` 与 `-D` 系统属性；仅允许内存/栈/模式与诊断前缀（`-xmx`/`-mx`/`-xms`/`-xss`/`-xint`/`-xcomp`/`-xmixed`/`-verbose`）、`-server`/`-client` 及经模块名校验的 `--add-modules`。
2. 对非字符串/空项、空白/控制字符/shell 元字符、`@` 参数文件及未列白名单标志（含 `-javaagent`、`-XX:`、`-D`）一律抛出 `ValueError`。
3. 在 `java()` 中对单次 `options` 调用 `_validate_java_options(java_options)`，在创建子进程前拦截危险选项（可提供 `trusted_raw_options` 透传口），同时保持 `-Xmx256m` 等合法选项与原有参数顺序不变。
