# 在 wasi-http 校验出站请求 path_with_query 必须为空或以斜杠/问号开头

## 背景与问题

在 Wasmtime `wasmtime-wasi-http` 请求行构造边界（`crates/wasi-http/src/lib.rs`、`crates/wasi-http/src/p2/types_impl.rs`）中，`HostOutgoingRequest::set_path_with_query` 仅用 `http::uri::PathAndQuery::from_str` 校验输入。由于其允许绝对 URI、`*` 与无前导斜杠路径，这些值会原样写入 HTTP/1.1 请求行，引发请求走私或目标主机重定向。

## 修复要求

1. 在 `crates/wasi-http/src/lib.rs` 实现 `parse_path_with_query`，要求输入为空或以 `/`、`?` 开头，并通过 `http::uri::Builder::new().path_and_query(...)` 校验合法性。
2. 在 `crates/wasi-http/src/p2/types_impl.rs` 的 `set_path_with_query` 中改用 `parse_path_with_query`，拒绝绝对 URI、`*` 与裸相对路径（返回 `Ok(Err(()))`），正常接受 `""`、`"/"`、`"/api/v1?x=1"`、`"?query=1"`。
