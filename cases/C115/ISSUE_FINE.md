# 在主进程 IPC 分发入口校验可信发送方与自有导出函数

## 背景与问题

在 `src/app/lib/ipc.js` 的 `initIpc` 中，`ipcMain.on('sync-func', ...)` 直接调用 `ipcSyncFuncs[name](...args)` 并写回 `event.returnValue`，`ipcMain.handle('async', ...)` 直接调用 `asyncGlobals[name](...args)`。两处入口均未校验 `event.sender` 是否来自当前主窗口，也未检查 `name` 是否为目标对象的自有函数属性，导致非主窗口发送方可执行特权操作，且诸如 `toString` 等原型链属性也会被误调用。

## 修复要求

1. 在 `src/app/lib/ipc.js` 中实现发送方与导出函数校验逻辑：通过 `globalState.get('win')` 确认存在主窗口且 `event.sender === win.webContents`，并通过 `Object.prototype.hasOwnProperty.call(obj, name) && typeof obj[name] === 'function'` 校验函数导出。
2. 在 `sync-func` 与 `async` 处理器中对未通过校验的请求记录安全错误并直接返回（不设置 `event.returnValue`、返回 `undefined` 且不调用目标函数）。
3. 保持受信任主窗口调用已导出同步函数及异步全局操作（如 `setTitle`）的正常行为。
