# 在 BoringSSL 适配层按读写游标与切片偏移计算 ByteBuf 原生地址

## 背景与问题

在 `codec-ohttp-hpke-classes-boringssl/src/main/java/io/netty/incubator/codec/hpke/boringssl/` 下，`BoringSSL.java` 的 `memory_address(ByteBuf)` 经 `internalNioBuffer` 取址时丢失了 `ByteBuffer.position()` 偏移；`BoringSSLAEADContext.java` 与 `BoringSSLCryptoOperation.java` 也直接调用该旧方法，导致池化直接缓冲区在非零游标或切片下传入错误的原生地址。

## 修复要求

1. 在 `BoringSSL.java` 中将 `memory_address(ByteBuffer)` 改为 `private`，移除 `memory_address(ByteBuf)`，新增 `readerMemoryAddress(ByteBuf)`、`writerMemoryAddress(ByteBuf)`、`memoryAddress(ByteBuf, int, int)` 及 `memoryAddressWithPosition(ByteBuffer)`。
2. `memoryAddress(buf, offset, len)` 在 `buf.hasMemoryAddress()` 时返回 `buf.memoryAddress() + offset`，否则通过 `internalNioBuffer(offset, len)` 叠加 `ByteBuffer.position()`。
3. 更新 `BoringSSLAEADContext.java`（nonce 改用 `readerMemoryAddress`）与 `BoringSSLCryptoOperation.java`（`directAad`/`directIn` 用 `readerMemoryAddress`，`directOut` 用 `writerMemoryAddress`），不再调用旧 `memory_address(ByteBuf)`，保持零偏移地址正确。
