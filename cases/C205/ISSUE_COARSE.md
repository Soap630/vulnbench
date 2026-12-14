# 修复 Electron 音视频捕获桌面应用未在打包阶段禁用危险运行时熔丝的安全漏洞

## 问题描述

基于 Electron 的跨平台音视频捕获桌面应用在打包发布流程中未配置 `@electron/fuses` 熔丝加固步骤。默认状态下，打包产出的 Electron 二进制仍开启了 `RunAsNode`（允许通过 `ELECTRON_RUN_AS_NODE=1` 将应用当作纯 Node 解释器运行）、`EnableNodeOptionsEnvironmentVariable`（允许通过 `NODE_OPTIONS` 注入模块）以及 `EnableNodeCliInspectArguments`（允许通过 `--inspect` 附加调试器），使已授权的桌面二进制可被滥用来绕过平台权限边界并执行任意代码。

## 修复目标

在 `electron-builder` 构建配置中接入 `afterPack` 钩子脚本并集成 `@electron/fuses` 的 `flipFuses` 逻辑，在 Linux/macOS/Windows 打包完成后自动定位目标 Electron 二进制并关闭 `RunAsNode`、`EnableNodeOptionsEnvironmentVariable` 与 `EnableNodeCliInspectArguments`（同时启用 `EnableCookieEncryption`），保持现有应用元数据与多平台构建配置兼容。
