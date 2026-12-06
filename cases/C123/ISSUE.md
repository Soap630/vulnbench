# 在执行器压入调用参数前预留值栈容量以防止溢出崩溃

## 背景与问题

在 `wasmi` 引擎执行器（`crates/wasmi/src/engine/mod.rs`）准备调用函数及处理可恢复调用参数时，直接调用 `self.stack.values.extend(params.call_params())` 将参数写入值栈，而未先通过 `self.stack.values.reserve(...)` 检查剩余容量是否满足要求。

当值栈最大容量较小或传入参数数量超过当前预留空间时，直接 `extend` 会触发未捕获的内部 panic（拒绝服务崩溃），而非按预期返回受控的 `TrapCode::StackOverflow` / `Error`。

## 修复要求

1. 在向 `self.stack.values` 扩展写入调用参数前，先根据参数长度调用 `self.stack.values.reserve(...)` 并传播栈溢出错误。
2. 保持正常 Wasm 函数调用、带参数的宿主/Wasm 互调以及合法值栈范围内的执行结果不变。
