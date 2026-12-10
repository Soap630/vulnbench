# 在 Zstd.getFrameContentSize 调用 JNI 前补全负值校验

## 背景与问题

`src/main/java/com/github/luben/zstd/Zstd.java` 中 `Zstd.getFrameContentSize(byte[] src, int srcPosition, int srcSize, boolean magicless)` 仅校验 `srcPosition >= src.length` 与 `srcPosition + srcSize > src.length`，缺失 `srcPosition < 0` 与 `srcSize < 0` 检查。跨 Java ↔ C/C++ JNI 边界时，负索引或负长度可穿透至 `getFrameContentSize0` 引发原生越界读。

## 修复要求

1. 在 `Zstd.getFrameContentSize` 调用 `getFrameContentSize0` 前，校验 `srcPosition < 0 || srcPosition >= src.length`，不满足时抛出 `ArrayIndexOutOfBoundsException`。
2. 校验 `srcSize < 0 || srcPosition + srcSize > src.length`，负长度或越界区间均抛出 `ArrayIndexOutOfBoundsException`。
3. 保留合法区间（含 `magicless` 为 `true`/`false`）透传至 `getFrameContentSize0` 并返回正确原始帧大小。
