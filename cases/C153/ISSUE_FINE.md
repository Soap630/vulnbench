# 在 Zstd 上下文与流对象持有压缩/解压字典期间保持共享锁以防止释放后使用

## 背景与问题

在 `zstd-jni` 的 Java/JNI 边界（`src/main/java/com/github/luben/zstd/` 下 `ZstdCompressCtx.java`、`ZstdDecompressCtx.java`、`ZstdInputStreamNoFinalizer.java`、`ZstdOutputStreamNoFinalizer.java`、`ZstdDirectBufferCompressingStreamNoFinalizer.java`）中，绑定 `ZstdDictCompress`/`ZstdDictDecompress` 时仅短暂获取并立即释放共享锁。因原生层仅存裸指针，提前 `dict.close()` 会释放内存引发释放后使用与崩溃。

## 修复要求

1. 上下文 `loadDict` 与流类绑定快速字典期间持久持有 `acquireSharedLock()`，使引用期间提前调用 `dict.close()` 抛出 `IllegalStateException`。
2. 替换/清空字典、绑定失败、`reset()` 与 `doClose()`/`close()` 时成对调用 `releaseSharedLock()` 并补充关闭检查，确保关闭后字典可安全 `close()` 且带字典压缩解压不变。
