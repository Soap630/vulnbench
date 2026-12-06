# 在 WAMR WASI poll_oneoff 中按订阅总数校验输入输出缓冲区边界

## 背景与问题

WebAssembly Micro Runtime (WAMR) 的 `wasi_poll_oneoff` 实现在校验 guest 传入的 `in`（订阅数组）与 `out`（事件输出数组）地址时，仅校验了单个元素大小（`sizeof(wasi_subscription_t)` 与 `sizeof(wasi_event_t)`），而未乘以 `nsubscriptions`（CVE-2026-54914 / GHSA-wj3p-xhqm-pffc）。当 guest 传入位于线性内存末尾的指针且 `nsubscriptions > 1` 时，宿主会越界读取或写入线性内存之外的宿主堆内存。

## 修复要求

1. 在 `libc-wasi` 与 `libc-uvwasi` 的 `wasi_poll_oneoff` 中，使用 64 位乘法计算 `nsubscriptions * sizeof(wasi_subscription_t)` 与 `nsubscriptions * sizeof(wasi_event_t)` 并传入 `validate_native_addr`。
2. 保持合法 `poll_oneoff` 与正常 WASI 模块执行行为不变。
