# 在组件模型 Flags 提升时校验位偏移不超过声明字段数

## 背景与问题

在 Wasmtime 组件模型类型提升边界（`crates/wasmtime/src/runtime/component/values.rs`）中，`push_flags` 解析 32 位标志掩码时循环仅判断 `while bits > 0`，随后直接按 `ty.names[offset as usize]` 索引 `TypeFlags` 字段名。若传入掩码包含高于 `ty.names.len()` 的置位比特（如 `0xFFFF_FFFF`），宿主侧会因切片越界发生 panic。

## 修复要求

1. 在 `crates/wasmtime/src/runtime/component/values.rs` 的 `push_flags` 循环条件中同时约束 `offset` 小于 `ty.names.len()`，安全忽略超出声明范围的高位比特且不触发 panic。
2. 保持声明范围内的合法标志位掩码提升结果与顺序完全不变。
