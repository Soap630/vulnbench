# 在 Wasmtime 的 crates/wasi/src/preview1.rs 中修复 Descriptors 在 fd_renumber 下的重复分配与溢出 panic

## 背景与问题

在 `crates/wasi/src/preview1.rs` 中，`Descriptors` 使用 `free: Vec<u32>` 存储回收的 FD，且 `renumber` / `push` 未正确处理 `from == to` 与 `to == u32::MAX` 边界情形：
1. `fd_renumber(0, 0)` 会将仍在使用中的描述符误推入空闲队列或导致后续分配冲突；
2. `fd_renumber(fd, u32::MAX)` 使 `used` 表最大键为 `u32::MAX`，下一次 `push` 计算 `max + 1` 时发生整数溢出 panic。

## 修复要求

1. 在 `crates/wasi/src/preview1.rs` 中将 `Descriptors::free` 改为去重有序集合（如 `BTreeSet<u32>`）并修复 `insert`/`push`/`remove`/`renumber` 的不变量维护，正确处理 `from == to` 及 `u32::MAX` 边界（使用 `checked_add` 与空闲槽位扫描，无可用槽位时返回 `Errno::Nfile` 或规范错误）。
2. 确保 `fd_renumber(0, 0)` 后打开新文件以及 `fd_renumber(fd, u32::MAX)` 后继续打开新文件均不发生宿主 panic，且分配到的新描述符大于标准错误号且不与现有描述符冲突。
3. 保持常规描述符重编号、关闭与读写功能正常。
