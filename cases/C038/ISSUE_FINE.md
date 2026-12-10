# 调整 uucore 中 safe_traversal 模块的 Unix 跨平台条件编译配置

## 背景与问题

在 `src/uucore/src/lib/features.rs` 与 `src/uucore/src/lib/lib.rs` 中，安全目录遍历模块 `safe_traversal` 的声明与 crate 根重导出均仅使用 `#[cfg(target_os = "linux")]` 门控，导致 macOS、FreeBSD 等支持 POSIX 后端的 Unix 平台无法引用 `uucore::safe_traversal`。

## 修复要求

1. 将两处 `pub mod safe_traversal;` 与 `pub use crate::features::safe_traversal;` 的条件编译属性统一改为 `#[cfg(all(unix, not(target_os = "redox")))]`。
2. 确保 Linux、macOS、FreeBSD 目标均公开导出，且模块声明与根导出条件一致。
3. 确保 Windows 与 Redox 目标继续不公开该模块且可正常构建，Linux 下 `safe_traversal` 既有单元测试通过。
