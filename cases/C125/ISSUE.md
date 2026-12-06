# 对本地命令执行器的环境变量与参数进行单引号安全转义以消除命令注入

## 背景与问题

`powsybl-core` 的 `UnixLocalCommandExecutor.execute` 在构造 `bash -c` 命令行时，将环境变量值未经引号包裹直接拼接，且将程序参数仅用双引号包裹而未转义内部元字符。当参数或环境变量包含 `$(...)`、反引号、双引号或 `;` 等 Shell 元字符时，会在 Linux `bash` 中触发任意命令执行（CVE-2026-55673 / GHSA-jqvf-j3ww-r8c7）。

## 修复要求

1. 在 `UnixLocalCommandExecutor` 中对环境变量值和每个程序参数使用单引号包裹并对内部单引号执行 `'\''` 转义，保留 `*PATH` 追加 `:$NAME` 行为。
2. 同步加固 `WindowsLocalCommandExecutor` 的参数与环境变量构造逻辑。
3. 保持合法命令与普通参数的正常执行输出与返回码不变。
