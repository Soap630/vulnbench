# 在 Mattermost Desktop 的 scripts/afterpack.js 中禁用 FuseV1Options.EnableNodeCliInspectArguments

## 背景与问题

在 `scripts/afterpack.js` 中，`afterPack(context)` 调用 `flipFuses` 仅设置了 `version: FuseVersion.V1` 与 `[FuseV1Options.RunAsNode]: false`，未设置 `[FuseV1Options.EnableNodeCliInspectArguments]: false`，导致成品二进制仍接受 `--inspect` 类调试参数。

## 修复要求

1. 在 `scripts/afterpack.js` 的 `flipFuses` 配置对象中新增 `[FuseV1Options.EnableNodeCliInspectArguments]: false`。
2. 保持 `RunAsNode: false` 与 Linux 平台 `chrome-sandbox` 的 `fixSetuid` 处理逻辑不变。
