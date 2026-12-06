# 在 Node 兼容层 child_process 启用 shell 选项时对独立参数列表执行安全转义

## 背景与问题

Deno 的 `ext/node/polyfills/internal/child_process.ts` 在 `normalizeSpawnArguments` 处理 `options.shell` 时，直接通过 `[file, ...args].join(' ')` 拼接命令字符串，未对数组参数中的 Shell 元字符进行转义（CVE-2026-27190 / GHSA-hmh4-3xvx-q5hr）。在 Linux 上传入包含 `;`、`$(...)` 或引号的参数数组时，经 `/bin/sh -c` 执行会触发命令注入。

## 修复要求

1. 当 `options.shell` 为真且提供了非空 `args` 数组时，对 `file` 及每个参数执行平台感知的 Shell 转义（Unix 下单引号包裹并转义内部单引号，Windows 下双引号与反斜杠转义）。
2. 当未提供 `args`（仅传入完整命令字符串）时保留原有 Shell 解释语义。
