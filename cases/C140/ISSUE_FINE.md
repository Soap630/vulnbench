# 在 Zstd JNI 直接缓冲区边界校验中避免 32 位整数溢出

## 背景与问题

在 `zstd-jni` 的 Java `DirectByteBuffer` 与 JNI C 边界（`src/main/native/jni_zstd.c`）中，`findDirectByteBufferFrameCompressedSize`、`decompressedDirectByteBufferSize` 与 `getDirectByteBufferFrameContentSize` 对应的 JNI 函数以 32 位 `jsize` 执行 `src_offset + src_size > src_cap` 或减法比较。传入正偏移与接近 `Integer.MAX_VALUE` 的长度时加法回绕为负数，绕过检查引发越界读。

## 修复要求

1. 在 `src/main/native/jni_zstd.c` 上述三个 JNI 函数中将 `src_offset`、`src_size` 与 `src_cap` 提升为 `int64_t` 后再做范围比较，越界或非法参数返回 `-ZSTD_error_GENERIC`（使 `Zstd.isError` 为真）。
2. 保持合法 `DirectByteBuffer` 的帧压缩大小、解压大小与帧内容大小查询结果不变。
