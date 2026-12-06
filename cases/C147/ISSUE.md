# 钳制 wasi-http 零值 between_bytes_timeout 以避免 Tokio interval 触发宿主 panic

## 背景与问题

Wasmtime `wasmtime-wasi-http` 的 `default_send_request` 直接将 guest 可控的 `between_bytes_timeout` 传入 `tokio::time::interval(...)`。当 guest 传入 0 纳秒超时（`Duration::ZERO`）时，Tokio 立即 panic 并终止整个宿主进程（CVE-2026-115385 / GHSA-mr2v-56j5-cmfc）。

## 修复要求

1. 在 `crates/wasi-http/src/default_send_request.rs` 中将 `Duration::ZERO` 钳制为 `Duration::new(0, 1)`（1 纳秒）后再创建 `tokio::time::interval`。
2. 保持非零超时和正常出站 HTTP 请求行为不变。
