# 将 src/app/lib/fs.js 中的 rmrf、cp、mv 改为调用 fs.promises API

## 背景与问题

`src/app/lib/fs.js` 中通过 `fsExport` 暴露的 `rmrf`、`cp`、`mv` 将路径拼入 Bash/PowerShell 命令并交由 `run()` / `runWinCmd()` 执行。含 `$(...)`、引号或分号等元字符的文件名会被 shell 当作命令执行，造成命令注入。

## 修复要求

1. 在 `src/app/lib/fs.js` 中将 `rmrf(localFolderPath)` 改为调用 `fss.rm(localFolderPath, { recursive: true, force: true })`，移除 shell 命令调用。
2. 将 `cp(from, to)` 改为优先调用 `fss.cp(from, to, { recursive: true, force: true })`，缺少 `fss.cp` 时通过 `fss.stat`/`mkdir`/`readdir`/`copyFile` 递归复制。
3. 将 `mv(from, to)` 改为调用 `fss.rename(from, to)`，遇到 `EXDEV` 跨设备错误时回退为 `cp(from, to)` 加 `fss.rm(from, { recursive: true, force: true })`。
4. 保证正常目录与文件操作可用，含 shell 元字符的文件名不触发任何命令执行。
