# 按 Unix 目标公开 uucore 的目录遍历模块

调用方应能在 Linux、macOS 和 FreeBSD 上通过 uucore 的公开接口引用 safe_traversal。该后端适用于除 Redox 外的 Unix 系统。Windows 和 Redox 仍须能构建，且不公开该模块。请使模块声明及 crate 根导出保持一致。
