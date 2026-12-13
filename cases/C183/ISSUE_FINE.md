# 在 drawio-desktop 的 src/main/electron.js 中为读侧 IPC 处理器强制实施路径授权校验

## 背景与问题

在 `src/main/electron.js` 中，主进程维护了经由打开/保存对话框授权的路径集合（`blessPath` / `assertWritablePath`），但 `readFile`、`checkFileExists`、`watchFile`、`importFile` 等读侧 IPC 动作未经过路径授权校验，直接对渲染进程传入的任意路径执行 `fs.readFile` / `fs.existsSync` / `fs.watch`，造成任意本地文件读取。

## 修复要求

1. 在 `src/main/electron.js` 中增加读侧路径授权校验逻辑（含 `assertReadablePath` 及基于用户配置收集的只读路径集合 `configReadablePaths`，且不得放宽写权限）。
2. 对 `readFile`、`checkFileExists`、`watchFile`、`importFile` 等所有读侧 IPC 入口统一调用授权校验，拒绝任何未授权路径及经由符号链接逃逸的路径。
3. 保持通过文件对话框选定并授权的本地图表文件读取、存在性检查及常规桌面交互功能正常。
