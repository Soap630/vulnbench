# 校验 JupyterLab Desktop 服务器信息 IPC 请求来源并限制 LabView 跨源导航

## 背景与问题

在 `src/main/utils.ts`、`src/main/app.ts` 与 `src/main/labview/labview.ts` 中：
1. `app.ts` 的 `get-server-info` IPC 处理器仅比较 `event.sender` 是否等于 `titleBarView` 或 `labView` 的 `webContents`，未校验 `labView` 发送帧当前所在 URL 是否与会话 Jupyter 服务器同源。
2. `labview.ts` 未在 `webContents` 上注册 `will-navigate` 导航守卫，笔记本中的恶意链接可将 `labView` 顶层帧导航到攻击者域名，随后直接调用暴露在 preload 中的 `get-server-info` 窃取 token。

## 修复要求

1. 在 `src/main/utils.ts` 中新增 `isSameServerOrigin(senderUrl, serverUrl): boolean`，严格比较两个 URL 的非不透明 `origin`（对缺失、非法 URL 及 `data:`/`about:blank` 等 `"null"` origin 一律返回 `false`）。
2. 在 `src/main/app.ts` 中区分 `titleBarView`（应用自有 UI，允许获取）与 `labView`（必须校验 `isSameServerOrigin(senderUrl, serverInfo.url)`，不匹配则返回 `undefined`）。
3. 在 `src/main/labview/labview.ts` 中注册导航守卫（`will-navigate`），对非同源顶层导航调用 `event.preventDefault()`（仅对 `http:`/`https:` 外部链接改交外部浏览器打开）。
