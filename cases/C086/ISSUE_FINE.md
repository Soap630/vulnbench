# 修复 botan_block_cipher_block_size 跨 C ABI 返回的零值与溢出

## 背景与问题

`src/lib/ffi/ffi_block.cpp` 中的 `botan_block_cipher_block_size(botan_block_cipher_t bc)` 在 `BOTAN_FFI_VISIT` 内直接 `static_cast<int>(b.block_size())`。`Botan::BlockCipher::block_size()` 返回 `size_t`，跨 C++ ↔ C ABI 窄化为 `int` 时，`0` 或超过 `INT_MAX` 的值会返回零或溢出为负数，与 FFI 错误码混淆。

## 修复要求

1. 在 `src/lib/ffi/ffi_block.cpp` 的 `botan_block_cipher_block_size` 中仅调用一次 `b.block_size()` 并缓存为 `const size_t`。
2. 当分组长度为 `0` 或 `!std::in_range<int>(bs)` 时，返回 `BOTAN_FFI_ERROR_INVALID_OBJECT_STATE`。
3. 有效正整数长度返回 `static_cast<int>(bs)`，保持 `AES-128`（返回 `16`）等正常查询与加解密往返不变。
