# 在将 InBuffer 传入底层 C zstd 前强制校验 pos 不超过缓冲区长度

## 背景与问题

`zstd-safe` 的 `InBuffer` 公开了 `src` 和 `pos` 两个字段，调用方可直接将 `pos` 设置为大于 `src.len()`。但 `InBuffer::wrap()` 未检查 `self.pos <= self.src.len()` 即构造 `ZSTD_inBuffer` 传入 C 端 `libzstd`（PR #384），导致 `ZSTD_seekable_compressStream` 等未做前置检查的 C 函数从 `src + pos` 越界读取内存。

## 修复要求

1. 在 `zstd-safe/src/lib.rs` 的 `InBuffer::wrap` 中检查 `if self.pos > self.src.len()` 并 panic，阻止越界 `ZSTD_inBuffer` 进入 C FFI。
2. 保持正常 `InBuffer` 压缩与流式解压功能不变。
