# 在进入 JNI 原生层前校验 Snappy 长度上限与数组切片范围

## 背景与问题

在 `src/main/java/org/xerial/snappy/Snappy.java` 中，`maxCompressedLength` 未拦截负值或接近 2 GB 时的 `int` 溢出；`arrayCopy` 调用 `impl.arrayCopy` 前缺少空引用与范围检查。同目录 `SnappyInputStream.java` 的 `read` 与 `SnappyOutputStream.java` 的 `write` 重载在换算字节偏移前亦无边界与溢出校验，易致越界切片进入原生层。

## 修复要求

1. 在 `Snappy.java` 的 `maxCompressedLength` 中对负值抛 `IllegalArgumentException`，原生结果 `< 0` 抛 `SnappyError(TOO_LARGE_INPUT)`，并在 `compress`/`rawCompress` 统一调用。
2. 在 `arrayCopy` 中校验 `null`（抛 `NullPointerException`）与 `checkArrayRange`；新增 `checkElementRange`，越界抛 `IndexOutOfBoundsException`，字节溢出抛 `SnappyError(TOO_LARGE_INPUT)`。
3. 在 `SnappyInputStream.java` 各 `read` 与 `SnappyOutputStream.java` 各 `write` 重载入口调用 `Snappy.checkElementRange`，保持正常压缩/解压与流读写不变。
