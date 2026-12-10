# 在 ZstdDictDecompress 构造器进入 JNI 前校验数组切片边界

## 背景与问题

`src/main/java/com/github/luben/zstd/ZstdDictDecompress.java` 中的构造器 `ZstdDictDecompress(byte[] dict, int offset, int length)` 直接调用 `init(dict, offset, length)`，未检查 `offset` 与 `length` 是否越界或发生整数溢出（如 `offset = 1, length = Integer.MAX_VALUE`），导致非法切片直达原生 JNI 层引发越界访问或崩溃。

## 修复要求

1. 在 `src/main/java/com/github/luben/zstd/ZstdDictDecompress.java` 的 `ZstdDictDecompress(byte[] dict, int offset, int length)` 中，于调用 `init(dict, offset, length)` 之前增加防溢出边界检查：`offset < 0 || length < 0 || offset > dict.length - length`。
2. 遇到负偏移、负长度、超出数组长度的切片、越过末尾的零长度切片或整数溢出组合时，立即抛出 `IllegalArgumentException`，不得调用原生 `init()`。
3. 保持合法切片的字典压缩/解压往返功能不变，并保留数组末尾合法空切片（`offset == dict.length, length == 0`）的既有语义。
