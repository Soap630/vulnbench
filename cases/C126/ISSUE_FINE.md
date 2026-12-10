# 消除 Nuclio Shell 运行时通过 sh -c 拼接参数的命令注入

## 背景与问题

在 `pkg/processor/runtime/shell/runtime.go` 的 `(*shell).processEvent` 中，当 `s.commandInPath` 为真时，代码通过 `exec.CommandContext(context, "sh", "-c", strings.Join(command, " "))` 执行目标程序，使事件头或配置中的 `;`、`|`、`$(...)` 被 `sh -c` 解释执行。此外，`(*shell).getCommandArguments` 在 `arguments == ""` 时调用 `strings.Split` 会产生多余的空参数项。

## 修复要求

1. 在 `processEvent` 中当 `s.commandInPath` 为真时，改为直接调用 `exec.CommandContext(context, command[0], command[1:]...)`，不经过 `sh -c`，确保含 `;`、`$(...)` 的参数仅按字面传递。
2. 在 `getCommandArguments` 中对 `arguments == ""` 直接返回 `nil`。
3. 保持常规命令（如 `echo`）经 `ProcessEvent` 执行的输出与事件处理功能正常。
