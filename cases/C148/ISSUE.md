# 在 wasi-http 校验出站请求 path_with_query 必须为空或以斜杠/问号开头

## 背景与问题

Wasmtime `wasmtime-wasi-http` 仅依赖 `http::uri::PathAndQuery` 解析 guest 设置的 `path_with_query`，而 `PathAndQuery` 允许 `http://evil.example/`、`*` 或无前导斜杠字符串。这些值会被原样写入 HTTP/1.1 请求行，引发请求走私或目标主机重定向（CVE-2026-119139 / GHSA-m6w2-jwq2-cv2c）。

## 修复要求

1. 在 `crates/wasi-http/src/lib.rs` 实现 `parse_path_with_query`，要求非空路径必须以 `/` 或 `?` 开头且符合 `PathAndQuery` 语法。
2. 在 `p2/types_impl.rs` 的 `set_path_with_query` 中使用该校验函数。
