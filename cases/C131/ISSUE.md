# 对自动更新 IPC 处理器的安装格式与重定向目标域名实施白名单校验

## 背景与问题

`streambert` 的 Electron 主进程 IPC 处理器 `download-and-install-update`（`src/ipc/player.js`）仅对初始 URL 做简单前缀匹配，未对 `format` 参数实施白名单限制，也未在跟随 HTTP 3xx 重定向时校验目标主机名与重定向次数（CVE-2026-48046 / GHSA-vj74-r9xm-37mj）。渲染进程可传入任意格式或利用重定向将下载导向不受信任的主机。

## 修复要求

1. 限制 `format` 仅允许已知安装包格式白名单（`exe`, `deb`, `pacman`, `dmg`, `dmg_arm64`, `appimage`）。
2. 严格校验初始 URL 的 `origin` 为 `https://github.com` 且 `pathname` 以 `/truelockmc/streambert/releases/download/` 开头。
3. 校验每次请求与重定向目标的 `hostname` 属于允许的 GitHub 下载域名白名单，并限制最大重定向深度。
