# 修复 ZstdDictCompress 与 ZstdDictDecompress 构造函数的切片校验

## 背景与问题

`src/main/java/com/github/luben/zstd/ZstdDictCompress.java` 与 `src/main/java/com/github/luben/zstd/ZstdDictDecompress.java` 调用原生 `init` 前的边界校验存在缺陷：前者仅查 `dict.length - offset < 0` 遗漏负值与上界；后者用 `offset > dict.length - length`，`length` 极大（如 `Integer.MAX_VALUE`）时发生整数下溢绕过，导致越界切片进入 JNI 原生层。

## 修复要求

1. 在 `ZstdDictCompress(byte[], int, int, int)` 与 `ZstdDictDecompress(byte[], int, int)` 调用 `init` 前，统一校验 `offset < 0 || length < 0 || length > dict.length - offset`。
2. 负偏移、负长度、普通越界或整数溢出组合均立即抛出 `IllegalArgumentException`，禁止调用 `init`。
3. 保留合法切片与数组末尾空切片（`offset == dict.length, length == 0`）的正常初始化、发布顺序及编解码功能。
