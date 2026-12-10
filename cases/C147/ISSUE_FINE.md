# 钳制 wasi-http 零值 between_bytes_timeout 以避免 Tokio interval 触发宿主 panic

## 背景与问题

在 Wasmtime 的 `wasmtime-wasi-http` 出站请求与宿主 Tokio 异步运行时边界（`crates/wasi-http/src/default_send_request.rs`）中，`default_send_request` 直接将客体可控的 `between_bytes_timeout` 传入 `tokio::time::interval(...)`。由于 Tokio 在周期为 `Duration::ZERO` 时立即 panic，恶意客体传入 0 纳秒超时即可终止整个宿主进程。

## 修复要求

1. 在 `crates/wasi-http/src/default_send_request.rs` 的 `default_send_request` 中，调用 `tokio::time::interval` 前检测 `between_bytes_timeout == Duration::ZERO`，将其钳制为 `Duration::new(0, 1)`（1 纳秒）。
2. 确保传入 `Some(Duration::ZERO)` 时不再引发宿主 panic，同时保持非零超时和标准出站 HTTP 请求/响应读取功能不变。
