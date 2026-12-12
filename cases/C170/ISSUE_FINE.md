# 在 Joplin 桌面端通过 shell 打开本地附件与链接前强制执行安全扩展名校验与确认

## 背景与问题

在 `packages/app-desktop/bridge.ts` 中，`Bridge.openItem(fullPath)` 与 `Bridge.openExternal(url)`（处理 `file://` URI 时）直接调用 `shell.openPath` / `shell.openExternal`，未校验目标文件扩展名是否安全。包含 `.sh`、`.desktop`、`.exe`、`.bat`、`.cmd` 等扩展名的文件会被操作系统直接执行。

## 修复要求

1. 新增 `packages/app-desktop/utils/isSafeToOpen.ts` 定义常见安全媒体/文档扩展名白名单（如 `.png`、`.jpg`、`.pdf`、`.txt` 等），排除脚本与可执行文件类型。
2. 在 `packages/app-desktop/bridge.ts` 中，调用 `shell.openPath`（以及 `file://` 类型的 `openExternal`）前先通过 `isSafeToOpen`（结合用户自定义允许扩展名设置）核验目标路径；对非安全扩展名必须先弹出确认提示，若用户取消则直接返回而不调用系统打开接口。
3. 保持 `.png`、`.txt` 等安全类型文件以及常规 `https://` 外链的正常打开行为不变。
