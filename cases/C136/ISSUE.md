# 在 Wasmtime 组件借用资源提升时强制执行句柄数量上限

## 背景与问题

在 Wasmtime 组件模型运行时（`crates/wasmtime/src/runtime/vm/component/resources.rs`）中，`ResourceTables::resource_lift_borrow` 在提升借用句柄时仅递增 `lend_count`（溢出时直接 `.unwrap()` panic），并未受 `HandleCounter` 的 Store 级资源上限约束。恶意组件可通过反复借用同一资源突破 `HandleCounter` 限制，导致宿主内存无界分配或进程 panic（DoS）。

## 修复要求

1. 在 `resource_lift_borrow` 中安全检查 `lend_count.checked_add(1)` 溢出，并通过 `HandleCounter` 对活跃借用执行上限计数，在 `exit_call` 归还借用时对称释放计数。
2. 保持在句柄上限范围内的正常资源创建、借用（`resource_lift_borrow`）与调用退出归还逻辑正常工作。
