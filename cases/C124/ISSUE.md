# 校验 OpenSSL PSK 与 Cookie FFI 回调返回的长度上限

## 背景与问题

在 `openssl/src/ssl/callbacks.rs` 中，PSK 客户端/服务端回调（`raw_psk_client`、`raw_psk_server`）以及 TLS 无状态 Cookie / DTLS Cookie 生成回调的 C FFI 跳板函数，会将 OpenSSL 分配的定长缓冲区包装为 Rust 切片传给用户回调，随后直接把用户回调返回的 `Ok(len)` 不加边界检查地回传给 OpenSSL C 代码。

如果回调返回的 `len` 大于实际提供的缓冲区容量，OpenSSL 会按该越界长度读取未初始化或越界的内存区域，造成越界读或内存安全漏洞。

## 修复要求

1. 在 PSK（客户端、服务端）及 Cookie（stateless、DTLS）生成回调跳板中，检查回调返回长度 `len <= cap`；若超出缓冲区容量，必须向 OpenSSL 返回失败状态（`0`），不写入越界长度。
2. 保持长度在缓冲区容量范围内的正常 PSK TLS 握手与 Cookie 生成回调完全正常工作。
