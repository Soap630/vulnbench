# 在 preload.js 中为 window.openExternalUrl 增加精确 URL 白名单校验

## 背景与问题

在 Electron 预加载脚本 `preload.js` 中，`init` 暴露的 `window.openExternalUrl(url)` 直接将任意参数转发给 `remote.shell.openExternal(url)`，缺少白名单校验。渲染进程可传入 `file://`、`javascript:` 或任意外部地址触发桌面宿主打开危险目标，造成跨平台网页与宿主权限失控。

## 修复要求

1. 在 `preload.js` 中定义仅包含完整产品主页 `https://akashrajpurohit.com` 的精确白名单（`allowedUrls` 与 `isValidUrl`）。
2. 修改 `window.openExternalUrl(url)`，仅当 `url` 与白名单完全匹配时才调用 `remote.shell.openExternal(url)`；对 `file:///etc/passwd`、`javascript:alert(1)`、其他域名及该站点子路径均拦截不转交。
3. 完整保留 `window.checkClipboard`、`window.writeToClipboard` 与 `window.clearClipboard` 的原有行为。
