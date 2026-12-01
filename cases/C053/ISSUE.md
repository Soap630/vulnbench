# 更新 WASI 文件系统组件继承的 Cargo 依赖

在 Wasmtime 47 维护线，将 WASI 文件系统组件所用的 cap-std 与 cap-fs-ext 的工作区依赖要求统一更新为 4.0.3，沿用该维护线原有的 Cargo 兼容升级规则。保留成员包从工作区继承这两项常规依赖的方式及其他构建配置。

修改 `source/` 中的历史 Cargo 清单，以该目录为根提交 unified diff。本题评测构建声明。
