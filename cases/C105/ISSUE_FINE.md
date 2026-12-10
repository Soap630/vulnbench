# 在解压流关闭后拦截配置更新并修复预编译字典共享锁管理

## 背景与问题

`src/main/java/com/github/luben/zstd/BaseZstdBufferDecompressingStreamNoFinalizer.java` 中 `setDict(byte[])`、`setDict(ZstdDictDecompress)` 与 `setLongMax(int)` 未检查 `closed` 即调用 JNI（`Zstd.loadDictDecompress`、`Zstd.loadFastDictDecompress`、`Zstd.setDecompressionLongMax`），关闭后调用会触发原生 `ZSTD_DStream` 释放后使用（UAF）。此外两 `setDict` 缺非空校验，且预编译字典锁在 `finally` 中过早释放。

## 修复要求

1. 三个方法均先检查 `if (closed)`，流已关闭时抛出 `IOException("Stream closed")`，不得调用原生方法或获取字典锁。
2. 两个 `setDict` 入口调用 `Objects.requireNonNull(dict, "dict")`，空参数抛出 `NullPointerException`。
3. `setDict(ZstdDictDecompress)` 加载失败时释放新锁并抛 `ZstdIOException`；成功时持有新锁，若存在旧 `active_dict` 则释放旧锁并更新 `active_dict = dict`，保持正常流配置与解压功能。
