# 在 Bruno 的 packages/bruno-electron/src/index.js 中为 setWindowOpenHandler 增加 http/https 协议校验

## 背景与问题

在 `packages/bruno-electron/src/index.js` 中，`mainWindow.webContents.setWindowOpenHandler` 直接执行 `require('electron').shell.openExternal(details.url)` 而未检查协议；同时 `packages/bruno-app/src/components/MarkDown/index.jsx` 对点击的 `<a>` 标签 `href` 也未做 `isValidUrl` 校验。

## 修复要求

1. 在 `packages/bruno-electron/src/index.js` 的 `setWindowOpenHandler` 中使用 `new URL(url)` 解析目标地址，仅在 `protocol` 属于 `['https:', 'http:']` 时调用 `require('electron').shell.openExternal(url)`，并用 `try/catch` 安全处理格式错误的 URL，始终返回 `{ action: 'deny' }`。
2. 在 `packages/bruno-app/src/components/MarkDown/index.jsx` 中结合 `isValidUrl(href)` 校验文档链接后再打开。
3. 保持正常的 `http://` 与 `https://` 链接通过 `shell.openExternal` 打开无回归。
