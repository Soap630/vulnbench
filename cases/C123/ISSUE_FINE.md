# 在执行器压入调用参数前预留值栈容量以防止溢出崩溃

## 背景与问题

在 `crates/wasmi/src/engine/mod.rs` 的 `EngineExecutor` 实现中，函数初始调用路径与宿主调用恢复路径均直接执行 `self.stack.values.extend(params.call_params())`，未事先调用 `self.stack.values.reserve(...)` 检查并扩充值栈容量。当引擎配置了较小的 `StackLimits` 且传入参数数量超过当前值栈上限时，`extend` 会直接触发未捕获 panic 导致进程崩溃，而非返回受控的栈溢出 `Error`。

## 修复要求

1. 在 `crates/wasmi/src/engine/mod.rs` 中两处压入 `params.call_params()` 之前，先取出 `call_params` 并调用 `self.stack.values.reserve(call_params.len())?` 预留值栈空间，超限时直接向上传播 `Err`（栈溢出错误）而不发生 panic。
2. 保持正常 `StackLimits` 范围内的 Wasm 函数调用、带参数调用与返回值行为完全不变。
