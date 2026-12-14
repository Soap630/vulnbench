# 在 pillow_heif/_pillow_heif.c 中使用 Py_ssize_t 修复三处图像平面缓冲区校验的整数溢出

## 背景与问题

在 `pillow_heif/_pillow_heif.c` 中，`_CtxWriteImage_add_plane`、`_CtxWriteImage_add_plane_la` 与 `_CtxWriteImage_add_plane_l` 均使用 `if (stride_in * height > buffer.len)` 校验输入缓冲区大小。因 `stride_in` 与 `height` 均为 32 位 `int`，当 `stride_in = 2147483647, height = 100` 或超大宽高相乘超过 `INT_MAX` 时，32 位有符号乘法溢出，绕过长度检查并在 `memcpy` 循环中发生越界读取 / SIGSEGV。

## 修复要求

1. 在 `pillow_heif/_pillow_heif.c` 的 `_CtxWriteImage_add_plane`、`_CtxWriteImage_add_plane_la` 和 `_CtxWriteImage_add_plane_l` 三处校验中将 `stride_in * height` 显式转为 `(Py_ssize_t)stride_in * height > buffer.len`（并安全防范无效负值）。
2. 确保上述三个入口在接收到 `stride=INT_MAX, height=100` 等溢出参数和小缓冲区时均抛出 `ValueError("image plane does not contain enough data")` 而非崩溃或静默越界。
3. 保持合法尺寸与足额缓冲区的 RGB/RGBA、LA、L 平面写入行为正常。
