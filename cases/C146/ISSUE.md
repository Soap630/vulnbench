# 限制 WASI OutputStream::check_write 返回额度以防止 guest 触发宿主超大内存分配

## 背景与问题

Wasmtime WASI 中 `SinkOutputStream::check_write` 返回 `Ok(usize::MAX)`（`StdioOutputStream` / `OutputFile` 返回 1 MiB），而 `write_zeroes` 等方法允许 guest 按 `check_write` 额度触发宿主分配，导致恶意 Wasm guest 可诱发宿主 OOM 崩溃（CVE-2026-115381 / GHSA-gqmc-89g8-p25r）。

## 修复要求

1. 将 `SinkOutputStream`、`StdioOutputStream`、`OutputFile` 与 `FileOutputStream` 的 `check_write` 上限统一限制为 `MAX_READ_SIZE_ALLOC`（64 KiB）。
2. 保持正常流写入与 `check_write` 正额度返回行为不变。
