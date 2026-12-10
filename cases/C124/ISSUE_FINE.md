# 校验 OpenSSL PSK 与 Cookie FFI 回调返回的长度上限

## 背景与问题

在 `openssl/src/ssl/callbacks.rs` 中，`raw_client_psk`、`raw_server_psk`、`raw_stateless_cookie_generate` 及 DTLS Cookie 生成回调跳板将 OpenSSL 定长缓冲区（容量为 `max_psk_len`、`ffi::SSL_COOKIE_LENGTH`、`ffi::DTLS1_COOKIE_LENGTH - 1`）包装为切片交由 Rust 回调写入，随后未检查边界即把 `Ok(len)` 回传给 C 层。若返回长度超出切片容量，OpenSSL 会执行越界内存读取。

## 修复要求

1. 在 `raw_client_psk` 与 `raw_server_psk` 中校验 `psk_len <= psk_sl.len()`，超出容量时返回 `0`。
2. 在 `raw_stateless_cookie_generate` 与 DTLS Cookie 回调跳板中校验 `len <= slice.len()`，超出容量时不写入 `*cookie_len` 并返回 `0`。
3. 保持返回长度在缓冲区容量范围内的正常 PSK 与 Cookie 回调行为不变。
