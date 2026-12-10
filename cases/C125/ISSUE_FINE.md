# 对本地命令执行器的环境变量与参数进行安全转义以消除命令注入

## 背景与问题

在 `computation-local/src/main/java/com/powsybl/computation/local/UnixLocalCommandExecutor.java` 的 `execute` 中，构造 `bash -c` 命令时直接拼接未加引号的环境变量值，且参数仅用未转义双引号包裹，导致 `$(...)` 或 `;` 等元字符被执行。同目录 `WindowsLocalCommandExecutor.java` 的 `execute` 亦未校验变量名/程序名或转义 `cmd.exe` 特殊字符。

## 修复要求

1. 在 `UnixLocalCommandExecutor.java` 中通过 `singleQuoteEscape`（`'` 转为 `'\''`）用单引号包裹环境变量值与各参数，保留 `*PATH` 追加 `:$NAME` 行为。
2. 在 `WindowsLocalCommandExecutor.java` 中校验变量名匹配 `[a-zA-Z_]\w*`、程序名不含 `"` 或空格（非法抛 `IllegalArgumentException`），并用 `escapeCmdEnvValue`/`escapeCmdArg` 转义 `%`、`!`、`^`、`"`、换行符与尾部反斜杠。
3. 保持合法命令（如 `echo`）及普通参数与环境变量的执行输出和退出码不变。
