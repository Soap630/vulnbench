# 在 wasi-http outgoing_handler::handle 中强制校验请求头 Content-Length

## 背景与问题

在 Wasmtime `wasmtime-wasi-http` 出站请求边界（`crates/wasi-http/src/p2/http_impl.rs`）中，`Content-Length` 此前仅在 `outgoing-request.body` 与 `outgoing-body.finish` 校验。客体跳过这两个调用直接触发 `outgoing_handler::Host::handle` 时，畸形或与空请求体冲突的 `Content-Length` 会直接发往网络，引发 HTTP 请求走私。

## 修复要求

1. 在 `crates/wasi-http/src/p2/http_impl.rs` 的 `outgoing_handler::Host::handle` 中调用 `crate::get_content_length(&req.headers)` 校验头部，解析错误时返回内部错误中止发送。
2. 当 `req.body.is_none()` 且 `content_length` 为非零值时返回 `Err(types::ErrorCode::HttpRequestBodySize(Some(0)).into())` 阻止发送。
3. 保持无 `Content-Length` 或 `Content-Length: 0` 的空请求体出站请求正常发送。
