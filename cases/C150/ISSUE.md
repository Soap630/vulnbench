# 在 WASI 路径重命名原语中严格拒绝普通文件携带尾部斜杠

## 背景与问题

Wasmtime WASI 的 `via_parent/rename.rs` 在剥离路径尾部斜杠以打开父目录时，未妥善在所有分支保留源路径与目标路径的尾部斜杠语义，导致带尾部斜杠的普通文件重命名行为异常或绕过目录类型检查（CVE-2026-119142 / GHSA-3r89-v5mq-j5xf）。

## 修复要求

1. 在 `crates/wasi/src/filesystem/primitives/via_parent/rename.rs` 中同时跟踪源路径与目标路径的尾部斜杠，对普通文件目标携带尾部斜杠的场景返回 `ENOTDIR` 错误。
2. 保持正常目录和普通文件重命名功能不变。
