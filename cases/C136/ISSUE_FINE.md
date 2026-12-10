# 在 Wasmtime 组件借用资源提升时强制执行句柄数量上限

## 背景与问题

在 Wasmtime 组件模型资源表边界（`crates/wasmtime/src/runtime/vm/component/resources.rs`）中，`ResourceTables::resource_lift_borrow` 仅递增 `Slot::Own` 的 `lend_count`（溢出时直接 `.unwrap()` panic），未将活跃借用计入 `HandleCounter` 的 Store 级上限。恶意组件反复借用同一资源可突破句柄限制，造成宿主无界内存分配或进程崩溃。

## 修复要求

1. 在 `ResourceTables::resource_lift_borrow` 中检查 `lend_count.checked_add(1)`，溢出时返回 `Err` 而非 panic。
2. 借用前校验 `counter.live >= counter.limit`，超限时返回错误拒绝；放行后同步递增 `counter.live` 与 `lend_count`。
3. 在 `ResourceTables::exit_call` 归还借用递减 `lend_count` 时对称递减 `counter.live`。
4. 保持限额内的 `resource_lower_own`、`resource_lift_borrow` 与 `exit_call` 正常工作。
