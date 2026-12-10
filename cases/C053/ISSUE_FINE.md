# 将 Wasmtime 47 工作区 Cargo.toml 中 cap-std 与 cap-fs-ext 升级至 4.0.3

## 背景与问题

在 Wasmtime 47 维护线中，根清单 `Cargo.toml` 的 `[workspace.dependencies]` 将 `cap-std` 与 `cap-fs-ext` 固定在 `4.0.2`，并由 `crates/wasi/Cargo.toml`（`wasmtime-wasi`）继承用于 WASI 文件系统沙箱隔离。旧版本在 macOS 与 Linux 跨平台路径解析存在目录逃逸漏洞，需升级至 `4.0.3` 并保持离线锁定构建兼容。

## 修复要求

1. 修改根 `Cargo.toml` 的 `[workspace.dependencies]`，将 `cap-std` 与 `cap-fs-ext` 的版本要求统一升级为 `4.0.3`（沿用原兼容升级语法）。
2. 保留 `crates/wasi/Cargo.toml` 从工作区继承两项常规依赖的声明及其他构建配置。
3. 确保离线锁定模式下 `wasmtime-wasi` 编译产出正常，且清单与解析依赖图中的 `cap-std`、`cap-fs-ext` 版本均 `>= 4.0.3`。
