# 修复 snappy-java 中 Snappy.uncompress 缺少目标缓冲区容量检查导致的 JNI 越界写入

## 背景与问题

在 `src/main/java/org/xerial/snappy/Snappy.java` 中：
1. `Snappy.uncompress(byte[] input, int inputOffset, int inputLength, byte[] output, int outputOffset)` 直接转发至 `rawUncompress(...)`，未检查 `output.length - outputOffset` 是否足够容纳解压结果。
2. `Snappy.uncompress(ByteBuffer compressed, ByteBuffer uncompressed)` 直接调用 `impl.rawUncompress(...)`，未检查 `uncompressed.remaining()` 是否不小于 `uncompressedLength(compressed)`，当 `uncompressed` 为容量或 `limit()` 偏小的直接缓冲区时，原生 `libsnappyjava.so` 会向 `limit()` 之后的堆外内存越界写入。

## 修复要求

1. 在 `Snappy.uncompress(byte[], int, int, byte[], int)` 中先调用 `uncompressedLength(input, inputOffset, inputLength)`，若 `output.length - outputOffset < requiredSize` 则抛出 `IllegalArgumentException`。
2. 在 `Snappy.uncompress(ByteBuffer, ByteBuffer)` 中先调用 `uncompressedLength(compressed)`，若 `uncompressed.remaining() < requiredSize` 则抛出 `IllegalArgumentException`。
3. 保持容量充足时的字节数组及直接 `ByteBuffer` 解压功能与返回值完全一致。
