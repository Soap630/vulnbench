# 同步 WASI HTTP 的工作区依赖与锁定版本

将工作区 http 依赖的兼容下限升级到 1.5.0，保留 WASI HTTP 成员的工作区继承，按登记清单更新 http 的直接依赖，保留其他依赖边。在 Cargo.lock 中同步包版本与官方校验和，离线登记见 dev/registry.json。

解析两份 Cargo 清单及锁文件，并独立核对 crates.io 校验和。 修改 `source/` 中的历史源码并提交 unified diff。摘取日期为 2026-12-01，原许可见 `licenses/`。
