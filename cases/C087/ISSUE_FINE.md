# 在 downloads.js 的 open-external 处理器中限制网页协议

## 背景与问题

`src/ipc/downloads.js` 的 `register` 中，`ipcMain.handle("open-external", ...)` 直接把渲染进程传入的 `url` 交给 `shell.openExternal(url)`。在跨平台 Electron 网页与宿主权限边界未校验协议，导致 `file://`、`smb://`、`javascript:` 等危险 URI 可被直接打开。

## 修复要求

1. 修改 `src/ipc/downloads.js` 的 `open-external` 处理器，在 `try/catch` 内使用 `new URL(url)` 解析链接。
2. 仅当 `parsed.protocol` 为 `"http:"` 或 `"https:"` 时，将原始 `url` 传给 `shell.openExternal(url)`。
3. 对其他所有协议（`file:`、`javascript:`、`smb:` 等）与非法字符串安全结束处理，绝不调用 `shell.openExternal`。
