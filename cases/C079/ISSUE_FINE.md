# 升级工作区 http 依赖至 1.5.0 并同步锁文件

## 背景与问题

`Cargo.toml` 的 `[workspace.dependencies]` 将 `http` 下限声明为 `1.3.1`，`Cargo.lock` 亦锁定为存在安全风险的 `1.3.1`（含旧依赖 `fnv`）。WASI HTTP 成员通过 `crates/wasi-http/Cargo.toml` 继承工作区 `http` 依赖，需同步升级清单与锁文件以满足离线锁定构建。

## 修复要求

1. 在 `Cargo.toml` 的 `[workspace.dependencies]` 中将 `http` 升级至 `1.5.0`（`>= 1.5.0`）。
2. 保持 `crates/wasi-http/Cargo.toml` 的工作区继承配置不变，不改动其他无关依赖边。
3. 同步更新 `Cargo.lock` 中 `http` 版本为 `1.5.0`、官方 crates.io 校验和及直接依赖（保留 `bytes`、`itoa`，移除 `fnv`），确保 `wasmtime-wasi-http` 离线 `--locked` 编译通过且解析的 `http` 版本均 `>= 1.5.0`。
