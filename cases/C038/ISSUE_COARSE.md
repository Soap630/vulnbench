# 扩展 uucore 安全目录遍历模块至非 Redox 的 Unix 平台

## 问题描述

核心工具库 `uucore` 的安全目录遍历能力目前仅在 Linux 平台上通过条件编译导出，导致 macOS、FreeBSD 等类 Unix 系统构建时无法引用该接口，缺失跨平台防目录穿越保护。该问题需通过调整条件编译配置解决。

## 修复目标

调整跨平台导出配置，使除 Redox 外的 Unix 系统（Linux、macOS、FreeBSD）均可公开使用该模块，同时确保 Windows 与 Redox 可正常构建且不公开该模块。
