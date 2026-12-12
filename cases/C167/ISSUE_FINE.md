# 对 JupyterLab Desktop 远程服务器连接对话框与欢迎页模板中的用户输入执行 HTML 转义

## 背景与问题

在 `src/main/remoteserverselectdialog/remoteserverselectdialog.ts` 的模板定义中，渲染 `recentServers` 列表时使用了 EJS 原始非转义标签 `<%- remote.url %>` 与 `<%- index %>`。若 `recentServers` 中包含如 `https://example.com/?x=<img src=x onerror=alert(1)>` 的恶意字符串，EJS 会将其作为原始 HTML 输出到菜单项中，导致对话框加载时触发 XSS。类似问题亦存在于 `src/main/welcomeview/welcomeview.ts` 中直接通过 `innerHTML` 渲染动态通知与历史路径处。

## 修复要求

1. 在 `src/main/remoteserverselectdialog/remoteserverselectdialog.ts` 中将 `<%- remote.url %>` 与 `<%- index %>` 改为 HTML 转义标签 `<%= remote.url %>` 与 `<%= index %>`（以及必要的其他动态插值转义）。
2. 在 `src/main/welcomeview/welcomeview.ts` 与 `src/main/welcomeview/preload.ts` 中改用结构化消息与安全 DOM 文本赋值替代未转义 HTML 拼接。
3. 保持正常的远程服务器 URL 展示、点击连接及删除历史记录等常规功能无回归。
