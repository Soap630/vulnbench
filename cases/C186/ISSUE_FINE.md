# 在 wasmtime-wasi 的 p0::poll_oneoff 中调用 consume_fuel_for_array 强制执行燃料记账

## 背景与问题

1. 在 `crates/wasi/src/p1.rs` 中，`WasiP1Ctx::consume_fuel_for_array` 用于在宿主复制 guest 数组前按字节大小扣除 hostcall fuel，但该方法此前为私有（`fn`）。
2. 在 `crates/wasi/src/p0.rs` 中，`wasi_unstable::WasiUnstable` 泛型实现于 `T: Snapshot1 + Send`，其 `poll_oneoff` 方法直接构造 `subs_array = subs.as_array(nsubscriptions)` 并在循环中向 `old_subs` 推入元素，从未调用 `consume_fuel_for_array(subs_array)`，使 guest 可以用极低燃料触发海量订阅分配。

## 修复要求

1. 在 `crates/wasi/src/p1.rs` 中将 `WasiP1Ctx::consume_fuel_for_array` 提升为 `pub(crate)`。
2. 在 `crates/wasi/src/p0.rs` 中将 `impl wasi_unstable::WasiUnstable for WasiP1Ctx` 绑定至 `WasiP1Ctx`，并在 `poll_oneoff` 分配 `old_subs` 前调用 `self.consume_fuel_for_array(subs_array)?;`。
3. 保证燃料充足时的常规 Preview 0 `poll_oneoff` 订阅与事件返回行为无回归。
