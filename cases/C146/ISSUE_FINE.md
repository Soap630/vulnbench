# 限制 WASI OutputStream::check_write 返回额度以防止 guest 触发宿主超大内存分配

## 背景与问题

在 Wasmtime 的 WASI 输出流与宿主内存分配边界中，`crates/wasi/src/p2/pipe.rs`（`SinkOutputStream`）的 `check_write` 返回 `Ok(usize::MAX)`，`crates/wasi/src/cli/stdout.rs`（`StdioOutputStream`）、`crates/wasi/src/cli/file.rs`（`OutputFile`）与 `crates/wasi/src/p2/filesystem.rs`（`FileOutputStream` 的 `FILE_WRITE_CAPACITY`）返回 1 MiB。因 `write_zeroes` 按该额度分配内存，恶意客体可诱发宿主 OOM。

## 修复要求

1. 将上述四个实现中的 `check_write` 返回值及 `FILE_WRITE_CAPACITY` 统一限制为 `crate::MAX_READ_SIZE_ALLOC`（64 KiB），并在 `crates/wasi-io/src/streams.rs` 补充文档说明。
2. 保持各输出流 `check_write` 返回正额度且 `write`/`flush` 正常工作。
