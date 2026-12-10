# 在 player.js 的 open-path-at-time 中校验媒体与字幕真实路径

## 背景与问题

`src/ipc/player.js` 的 `register` 中，`open-path-at-time` IPC 处理器直接将渲染进程传入的 `filePath` 和 `subtitlePaths` 交给 `mpv`/`vlc`（`tryLaunch`）或 `shell.openPath`。跨平台网页与宿主权限边界缺失校验，可执行脚本（如 `.sh`）或伪装符号链接（`disguised.mp4 -> payload.sh`）会被打开或传入播放器。

## 修复要求

1. 在 `src/ipc/player.js` 中定义 `ALLOWED_MEDIA_EXTENSIONS`（`.mp4`、`.mkv`、`.avi`、`.mov`、`.webm`、`.m4v`、`.ts`、`.m2ts`、`.m3u8`）与 `ALLOWED_SUBTITLE_EXTENSIONS`（`.srt`、`.ass`、`.ssa`、`.vtt`、`.sub`、`.idx`、`.sup`），并实现 `validateMediaPath(p, allowedExts)`。
2. `validateMediaPath` 须同时校验原路径和 `fs.realpathSync` 解析后真实路径的扩展名均在白名单内，否则返回 `null`。
3. 主媒体校验失败时静默返回（不调用 `tryLaunch` 或 `shell.openPath`）；过滤非法 `subtitlePaths`；所有播放器启动与回退均使用 `safeFilePath` 及合法字幕路径。
