# 在组件模型 Flags 提升时校验位偏移不超过声明字段数

## 背景与问题

在 Wasmtime 组件模型值提升逻辑（`crates/wasmtime/src/runtime/component/values.rs`）中，`push_flags` 仅循环判断 `while bits > 0` 并按 `ty.names[offset as usize]` 索引字段名。如果传入的 32 位标志掩码包含高于 `ty.names.len()` 的置位比特，会导致宿主侧切片越界 panic。

## 修复要求

1. 在 `push_flags` 循环条件中同时约束 `offset` 小于 `ty.names.len()`，忽略超出声明范围的高位比特。
2. 保持声明范围内的正常 flags 位掩码提升结果完全不变。
