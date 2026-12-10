# 对自动更新 IPC 处理器的安装格式与重定向目标域名实施白名单校验

## 背景与问题

在 `src/ipc/player.js` 的 `register` 中，`ipcMain.handle("download-and-install-update", ...)` 未校验 `format` 白名单，对初始 `url` 仅做简单前缀匹配，且 `doRequest` 跟随 HTTP 3xx 重定向时未限制重定向次数与目标主机名，可被利用下载不可信来源或非法格式安装包。

## 修复要求

1. 优先校验 `format` 属于 `["exe", "deb", "pacman", "dmg", "dmg_arm64", "appimage"]`，非法时在发起请求前返回 `{ ok: false, error: ... }`。
2. 安全解析 `url`，校验 `origin` 为 HTTPS 的 `github.com` 且 `pathname` 以 `/truelockmc/streambert/releases/download/` 开头，否则返回 `{ ok: false, error: ... }`。
3. 在 `doRequest(reqUrl, redirectDepth = 0)` 中限制最大重定向深度（不超过 5），并校验每次请求及重定向 `hostname` 属于白名单（`github.com`、`objects.githubusercontent.com`、`release-assets.githubusercontent.com`），保持官方 CDN 重定向正常。
