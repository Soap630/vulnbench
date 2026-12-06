# 在 Zstd JNI 直接缓冲区边界校验中避免 32 位整数溢出

## 背景与问题

`zstd-jni` 的 `src/main/native/jni_zstd.c` 在校验 `DirectByteBuffer` 的偏移量与长度范围时使用 32 位有符号 `jsize` 执行 `src_offset + src_size > src_cap` 或 `src_cap - src_size` 运算（CVE-2026-87823 / GHSA-jfr6-9xqw-2g2q）。当传入接近 `INT_MAX` 的正数参数时，32 位加法溢出为负数，绕过边界检查并导致原生层越界读。

## 修复要求

1. 在 `jni_zstd.c` 的相关直接缓冲区边界校验中将运算数提升至 64 位整数（`int64_t`）后再比较，消除有符号 32 位溢出。
2. 保持合法 `DirectByteBuffer` 帧大小查询与压缩解压功能正常。
