# 在 Tabby Electron 的 platform.service.ts 与 sftpContextMenu.ts 中增加 SFTP 路径边界校验

## 背景与问题

1. 在 `tabby-electron/src/services/platform.service.ts` 中，`ElectronDirectoryDownload.createDirectory(relativePath)` 与 `createFile(relativePath, mode, size)` 直接执行 `path.join(this.basePath, relativePath)` 并立即调用 `fs.mkdir` / 创建 `ElectronFileDownload`。
2. 在 `tabby-electron/src/sftpContextMenu.ts` 中，`EditSFTPContextMenu.edit` 直接执行 `path.join(tempDir, item.name)` 作为本地临时下载路径。
3. 当远端 SFTP 条目携带 `../../pwned` 等穿越序列时，客户端会在目标目录或临时目录之外创建目录与文件。

## 修复要求

1. 在 `tabby-electron/src/services/platform.service.ts` 中实现并导出 `resolveInsideBase(basePath, relativePath)`：使用 `path.resolve` 与 `path.relative` 校验解析目标必须位于 `basePath` 内部，越界时抛出异常。
2. 将 `ElectronDirectoryDownload.createDirectory`、`ElectronDirectoryDownload.createFile` 及 `tabby-electron/src/sftpContextMenu.ts` 中 `EditSFTPContextMenu.edit` 的 `path.join` 全部替换为 `resolveInsideBase`。
3. 保持合法嵌套相对路径与普通文件名的目录创建、文件下载及临时编辑功能正常工作。
