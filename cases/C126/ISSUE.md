# 消除 Nuclio Shell 运行时通过 sh -c 拼接参数的命令注入

## 背景与问题

Nuclio 的 Shell 运行时（`pkg/processor/runtime/shell/runtime.go`）在目标命令位于 `PATH` 中（`s.commandInPath == true`）时，会将可执行文件名与来自事件头/配置的参数用空格拼接后传给 `sh -c`。当事件参数包含 `;`、`|`、`$()` 等 shell 元字符时，会被 shell 解释为额外 OS 命令执行，造成严重的远程命令注入漏洞。

## 修复要求

1. 在 `processEvent` 执行 PATH 中的可执行程序时，改为直接通过 `exec.CommandContext(context, command[0], command[1:]...)` 启动目标进程，不经过 `sh -c` 解析。
2. 正确处理空参数字符串情况（避免向目标程序传入多余空参数），并保持常规命令执行、标准输入传递与输出返回功能正常。
