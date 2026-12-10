# 补齐 StreamingXXHash32JNI/64JNI 入口校验并修复零长度边界检查

## 背景与问题

`src/java/net/jpountz/xxhash/StreamingXXHash32JNI.java` 与 `StreamingXXHash64JNI.java` 的 `update(byte[], int, int)` 进入 `XXHashJNI` 前未校验数组边界；同时 `src/java/net/jpountz/util/SafeUtils.java` 与 `ByteBufferUtils.java` 的 `checkRange` 仅在 `len > 0` 时检查 `off`，漏检 `len == 0` 时的非法偏移与空引用。

## 修复要求

1. 在 `SafeUtils.checkRange(byte[] buf, int off, int len)` 中于 `checkLength(len)` 后始终校验 `off < 0 || off > buf.length - len`（同时触发空检查），非法时抛 `ArrayIndexOutOfBoundsException`。
2. 在 `ByteBufferUtils.checkRange(ByteBuffer buf, int off, int len)` 中采用一致逻辑校验 `off < 0 || off > buf.capacity() - len`，非法时抛 `ArrayIndexOutOfBoundsException`。
3. 在 `StreamingXXHash32JNI.update` 与 `StreamingXXHash64JNI.update` 中于 `checkState()` 后调用 `SafeUtils.checkRange(bytes, off, len)`，并保持合法切片与末尾空切片（`off == length, len == 0`）正常可用。
