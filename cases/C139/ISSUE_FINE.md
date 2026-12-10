# 在 WAMR WASI poll_oneoff 中按订阅总数校验输入输出缓冲区边界

## 背景与问题

在 WAMR 的 Wasm 线性内存与 C 原生 WASI 边界（`core/iwasm/libraries/libc-wasi/libc_wasi_wrapper.c`、`core/iwasm/libraries/libc-uvwasi/libc_uvwasi_wrapper.c`）中，`wasi_poll_oneoff` 调用 `validate_native_addr` 仅校验单元素大小 `sizeof(wasi_subscription_t)` 与 `sizeof(wasi_event_t)` 而未乘以 `nsubscriptions`，当指针靠近内存末尾且 `nsubscriptions > 1` 时引发宿主越界读写。

## 修复要求

1. 在两个包装文件的 `wasi_poll_oneoff` 中使用 64 位乘法计算 `(uint64)nsubscriptions * sizeof(wasi_subscription_t)` 与 `(uint64)nsubscriptions * sizeof(wasi_event_t)` 并传入 `validate_native_addr`。
2. 校验失败返回 `(wasi_errno_t)-1` 拦截越界访问，同时保持合法 `poll_oneoff` 正常执行。
