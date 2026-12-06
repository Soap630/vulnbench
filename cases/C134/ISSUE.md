# 在进入 JNI 原生层前校验 Snappy 长度上限与数组切片范围

## 背景与问题

`snappy-java` 的 `Snappy.arrayCopy`、`Snappy.maxCompressedLength` 以及 `SnappyInputStream` / `SnappyOutputStream` 的数组读写方法未在 Java 侧完整校验数组非空、偏移非负、长度非负与 `offset + length <= array.length`（含 32 位整数溢出），可能导致越界长度直接进入 JNI 层引发原生内存越界读写或 JVM 崩溃。

## 修复要求

1. 在 `Snappy.java` 中提供并调用数组及字节范围校验，拦截负偏移、负长度、超出数组边界及 `maxCompressedLength` 溢出输入。
2. 在 `SnappyInputStream.java` 与 `SnappyOutputStream.java` 的各类 `read`/`write` 重载中对目标数组范围执行前置校验。
3. 保持合法数组偏移/长度及常规输入范围的计算与流读写行为不变。
