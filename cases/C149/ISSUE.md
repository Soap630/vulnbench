# 在 wasi-http outgoing_handler::handle 中强制校验请求头 Content-Length

## 背景与问题

Wasmtime `wasmtime-wasi-http` 仅在 `outgoing-request.body` 和 `outgoing-body.finish` 中校验 `Content-Length` 头。若 guest 从未获取或结束 body 即调用 `outgoing_handler::handle` 发送请求，重复或非法的 `Content-Length` 请求头会被发送到线缆上，造成 HTTP 请求走私或非预期错误（CVE-2026-126408 / GHSA-3982-jqvv-277m）。

## 修复要求

1. 在 `crates/wasi-http/src/p2/http_impl.rs` 的 `outgoing_handler::Host::handle` 中调用 `get_content_length(&req.headers)`，并在无 body 却声明非零 `Content-Length` 时返回错误。
2. 保持正常无 body 或有效 `Content-Length: 0` 出站请求正常发送。
