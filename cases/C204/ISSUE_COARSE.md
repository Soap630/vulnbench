# 修复 Electron 桌面客户端打包钩子未禁用 Node CLI 调试熔丝的安全缺陷

## 问题描述

基于 Electron 构建的跨平台桌面协作客户端在构建打包的 `afterPack` 阶段使用 `@electron/fuses` 修改成品二进制中的运行时安全熔丝（Fuses）。当前打包脚本仅关闭了 `RunAsNode` 熔丝，但未关闭 `EnableNodeCliInspectArguments` 熔丝。这使得本地低权限攻击者或恶意启动参数能够通过 `--inspect`、`--inspect-brk` 等 Node.js 调试命令行标志附加到已签名的桌面客户端进程并执行任意 JavaScript 代码。

## 修复目标

在打包后熔丝配置脚本中补充禁用 `EnableNodeCliInspectArguments` 熔丝，同时保留已有的 `RunAsNode` 禁用与 Linux 沙箱二进制权限设置逻辑，确保打包后的 Linux/跨平台客户端二进制实际落盘的熔丝位均处于安全关闭状态。
