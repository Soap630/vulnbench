# 在 Zstd JNI 直接缓冲区字典训练前校验样本长度非负与总大小上限

## 背景与问题

在 `src/main/native/jni_zdict.c` 的 `Java_com_github_luben_zstd_Zstd_trainFromBufferDirect0` 中，函数通过 `GetDirectBufferAddress` 获取 `samples` 缓冲区指针并将 Java `sampleSizes` 拷贝为 `size_t` 数组后直接传入 `ZDICT_trainFromBuffer`，但未通过 `GetDirectBufferCapacity` 检查容量：
1. 若 `sampleSizes` 中包含负数，`size_t` 转换或后续读取会越界；
2. 若所有样本长度累加值大于 `samples` 直接缓冲区的容量，`ZDICT_trainFromBuffer` 将越界读取堆外内存。

## 修复要求

1. 在 `Java_com_github_luben_zstd_Zstd_trainFromBufferDirect0` 中读取 `samples` 直接缓冲区容量并检查有效性。
2. 遍历 `sampleSizes` 时拒绝任意 `< 0` 的元素，同时累加样本总长度（注意防范溢出或越界）并在总长度超过 `samples` 缓冲区容量时中止调用、正确释放临界数组与临时内存并返回错误码（如 `-ZSTD_error_srcSize_wrong` 或非零错误码）。
3. 保持合法样本直接缓冲区训练字典及使用生成字典执行压缩/解压的功能正常。
