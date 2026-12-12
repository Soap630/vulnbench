# 在 rustls-ffi 创建客户端连接时复制 server_name 消除跨语言 FFI 释放后使用

## 背景与问题

在 `librustls/src/client.rs` 的 `rustls_client_config::client_connection_new_impl`（服务于 `rustls_client_connection_new` 与 `rustls_client_connection_new_alpn`）中，代码通过 `CStr::from_ptr(server_name)` 获取借用字符串后直接调用 `server_name.try_into()` 构造 `ServerName<'_>`。由于 FFI 指针解引用产生不受约束的生命周期，`ServerName` 实际借用了调用方传入的 C 内存块，未复制字节内容。调用方在函数返回后若修改或 `free` 该缓冲区，后续 `rustls_connection_write_tls` 读取 SNI 时即发生 Use-After-Free。

## 修复要求

1. 在 `librustls/src/client.rs` 中将解析得到的 `ServerName` 调用 `.to_owned()` 转换为 `ServerName<'static>` 独立所有权副本后再传给 `ClientConnection::new_with_alpn`。
2. 在 `librustls/src/client.rs` 与 `librustls/src/rustls.h` 的对应接口文档注释中明确说明函数会复制 `server_name` 内容。
3. 保持合法域名连接创建、SNI 正常写入以及非法主机名返回 `RUSTLS_RESULT_INVALID_DNS_NAME_ERROR` 的行为不变。
