# 在将 InBuffer 传入底层 C zstd 前强制校验 pos 不超过缓冲区长度

## 背景与问题

在 `zstd-rs` 的 Rust `zstd-safe` 封装与 C `libzstd` FFI 边界（`zstd-safe/src/lib.rs`）中，`InBuffer<'a>` 公开了 `src: &'a [u8]` 与 `pos: usize` 字段，调用方可将其 `pos` 设为大于 `src.len()`。`InBuffer::wrap` 构造 `zstd_sys::ZSTD_inBuffer` 前未校验 `self.pos <= self.src.len()`，导致未做前置检查的底层 C 函数从 `src + pos` 越界读取内存。

## 修复要求

1. 在 `zstd-safe/src/lib.rs` 的 `InBuffer::wrap` 中检查 `if self.pos > self.src.len()` 并立即 `panic!`，确保在跨越 C FFI 边界前阻断越界 `ZSTD_inBuffer`（不依赖后续清理阶段才检查）。
2. 在 `InBuffer` 文档注释中补充 `pos <= src.len()` 不变量说明。
3. 保持正常 `InBuffer` 流式压缩（`CCtx::compress_stream2`）与解压往返功能不变。
