# 移除 Electron 预加载桥与主进程中的通用 EXEC IPC 通道

## 背景与问题

Electron 跨平台渲染层与主进程边界暴露了任意命令执行通道：`electron/shared-with-frontend/ipc-events.const.ts` 定义了 `IPC.EXEC`，`electron/preload.ts` 暴露了 `exec: (command: string) => _send('EXEC', command)`，`electron/ipc-handler.ts` 的 `initIpcInterfaces` 调用了 `initExecIpc()`，使渲染层失陷时可直接执行任意宿主命令。

## 修复要求

1. 在 `electron/shared-with-frontend/ipc-events.const.ts` 的 `IPC` 枚举中删除 `EXEC = 'EXEC'`，保留 `TRANSFER_SETTINGS_TO_ELECTRON`、`BACKUP` 等正常事件。
2. 在 `electron/preload.ts` 桥接对象中删除 `exec` 方法，保留 `updateTodayTasks`（发送 `TODAY_TASKS_UPDATED`）等接口。
3. 在 `electron/ipc-handler.ts` 的 `initIpcInterfaces` 中删除 `initExecIpc()`，保留 `initGlobalShortcutsIpc()` 与 `initClipboardImageHandlers()` 初始化。
