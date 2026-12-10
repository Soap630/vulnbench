# 在 Node 兼容层 child_process 启用 shell 选项时对独立参数列表执行安全转义

## 背景与问题

在 Deno 的 Node 兼容层与系统 Shell 边界（`ext/node/polyfills/internal/child_process.ts`）中，`normalizeSpawnArguments` 处理 `options.shell` 时直接执行 `[file, ...args].join(" ")`，未转义参数中的 Shell 元字符（`;`、`$(...)`、反引号、换行符），且 `transformDenoShellCommand` 的正则遗漏 `\n` 与 `\r`，导致经 `/bin/sh -c` 触发命令注入。

## 修复要求

1. 在 `ext/node/polyfills/internal/child_process.ts` 实现 `escapeShellArg`：Unix 下用单引号包裹并转义内部单引号，Windows 下用双引号包裹并转义双引号与反斜杠。
2. `options.shell` 为真且 `args.length > 0` 时对 `file` 及每个参数转义后拼接；`args` 为空时保留 `file` 原样以维持 Shell 字符串解释语义。
3. 在 `transformDenoShellCommand` 的元字符检测正则中补充 `\n` 与 `\r`。
