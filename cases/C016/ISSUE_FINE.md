# 在卷积滤镜 Python 规则与 C 扩展中拦截非正数 columns 参数

## 背景与问题

`thumbor/filters/convolution.py` 中 `Filter.convolution` 使用 `BaseFilter.PositiveNumber` 匹配 `columns`（允许 `0`），同时 `thumbor/ext/filters/_convolution.c` 的 `_convolution_apply()` 未校验 `columns_count <= 0` 即直接执行 `kernel_size % columns_count` 与 `kernel_size / columns_count`，传入 `0` 会触发 `SIGFPE` 除零崩溃。

## 修复要求

1. 在 `thumbor/ext/filters/_convolution.c` 的 `_convolution_apply()` 中，于任何以 `columns_count` 为除数的运算前校验 `columns_count <= 0`；不合法时调用 `PyErr_SetString(PyExc_ValueError, ...)` 并返回 `NULL`。
2. 在 `thumbor/filters/convolution.py` 的 `Filter.convolution` `@filter_method(...)` 中将 `BaseFilter.PositiveNumber` 改为 `BaseFilter.PositiveNonZeroNumber`，使滤镜正则拒绝 `columns=0`。
3. 保持合法正整数列数（如 `3x3`、`columns=3`）的正则匹配与 `_convolution.apply()` 正常处理不变。
