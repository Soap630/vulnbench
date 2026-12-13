# 在 wasmtime-wasi-http p3 中校验多值/不匹配 Content-Length 并过滤转发 trailers 禁止头

## 背景与问题

1. 在 `crates/wasi-http/src/lib.rs` 与 `field_map.rs` 中，`get_content_length` 仅取首个 `content-length` 值且 `FieldMap::append` 未禁止多个 `Content-Length` 头。
2. 在 `crates/wasi-http/src/p3/body.rs` 与 `response.rs` 中，`Limited::is_end_stream` 直接委托给底层 `self.body.is_end_stream()`，可能在发送字节数小于 `limit` 时提前报告流结束；且 `Response::into_http_with_getter` 对 `Body::Host` 分支未按 `content_length` 施加长度校验，也未过滤 trailers 中的禁止头。
3. 在 `crates/wasi-http/src/ctx.rs` 与 `request.rs` 中，转发 `Body::Host` 的 trailers 未经过 `is_forbidden_header` 过滤。

## 修复要求

1. 在 `field_map.rs` 与 `lib.rs` 中拒绝多个 `Content-Length` 头，并抽取公共 `remove_forbidden` 辅助函数。
2. 在 `ctx.rs` 中新增 `ForbiddenHeaderFilter` 与 `WasiHttpHooks::forbidden_header_filter()`；在 `p3/body.rs` 中修复 `Limited::is_end_stream`（要求 `self.sent == self.limit && self.body.is_end_stream()`）并提供 `with_filtered_trailers`。
3. 在 `p3/request.rs` 与 `p3/response.rs` 的 `Body::Host` 分支同时执行 `with_filtered_trailers` 及 `content_length` 精确长度校验。
