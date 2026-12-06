# 题目 C153：在 Zstd 上下文与流对象持有压缩/解压字典期间保持共享锁以防止释放后使用

## 背景与问题描述

`zstd-jni` 通过 JNI 将 Java 包装对象 `ZstdDictCompress` / `ZstdDictDecompress` 内部的原生 `ZSTD_CDict*` / `ZSTD_DDict*` 指针绑定到 `ZstdCompressCtx`、`ZstdDecompressCtx` 以及流式压缩/解压对象中（底层调用 `ZSTD_CCtx_refCDict` / `ZSTD_DCtx_refDDict` 仅保存裸指针而不增加引用计数）。

修复前，`loadDict(ZstdDictCompress)` / `loadDict(ZstdDictDecompress)` 与 `setDict(...)` 仅在调用原生绑定函数的 `try/finally` 块内短暂获取并立刻释放字典的共享锁（`acquireSharedLock()` / `releaseSharedLock()`）。因此绑定完成后，外部代码一旦调用 `dict.close()` 就会直接释放底层 C 字典内存，而上下文或流对象仍保留指向已释放内存的悬空指针，后续压缩/解压操作将触发跨语言 Use-After-Free（CWE-416）乃至 JVM SIGSEGV。

## 修复要求

1. 在 `ZstdCompressCtx`、`ZstdDecompressCtx` 及相关流对象绑定快速字典（`ZstdDictCompress` / `ZstdDictDecompress`）期间持久持有字典的共享锁，使正在被引用的字典无法被 `dict.close()` 提前释放。
2. 当上下文或流对象替换字典（加载新字典、清空字典或改用字节数组字典）、调用 `reset()` 或调用 `close()` 时，成对释放先前持有的字典共享锁，确保上下文关闭后字典可正常 `close()` 且无泄漏。
3. 保持正常的带字典压缩与解压往返功能不变。
