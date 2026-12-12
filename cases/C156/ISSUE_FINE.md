# 在调用 Snappy 原生压缩解压前全量校验缓冲区边界与声明长度

## 背景与问题

在 `src/main/java/org/xerial/snappy/Snappy.java` 与 `src/main/java/org/xerial/snappy/SnappyFramedInputStream.java` 中：
1. `Snappy.rawCompress`、`Snappy.rawUncompress`、`Snappy.compress`、`Snappy.uncompress` 等数组与 `ByteBuffer` 重载方法未在调用 `impl.rawCompress`/`impl.rawUncompress` 前完整核验负偏移/负长度、数组越界、输出缓冲区剩余容量是否足够容纳解压结果或 `maxCompressedLength`。
2. `Snappy.uncompressedLength` 对压缩头声明的未压缩长度缺少与实际压缩输入规模相匹配的上界校验，畸形帧可诱导分配超大缓冲区。
3. `SnappyFramedInputStream.ensureBuffer()` 遇到 `FrameAction.SKIP` 时递归调用自身，大量 4 字节空跳过块可触发 `StackOverflowError`。

## 修复要求

1. 在 `Snappy.java` 的压缩、解压及长度查询入口中补充完整的边界检查：拦截负偏移/长度、输入区间越界、输出空间不足，以及超出单字节压缩比理论上限的声明解压长度，抛出 `IllegalArgumentException`/`IndexOutOfBoundsException`/`SnappyError`。
2. 将 `SnappyFramedInputStream.ensureBuffer()` 中跳过 `FrameAction.SKIP` 块的逻辑改为循环迭代，避免深递归。
3. 保持正常的字节数组、直接 `ByteBuffer` 及 `SnappyFramedOutputStream`/`SnappyFramedInputStream` 往返压缩解压完全兼容。
