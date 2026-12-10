# 校验应用数据接口的 appid 分隔符与最终文件路径边界

## 背景与问题

在 `src/interfaces/applicationData.js` 中，`validateAppId` 仅检查 `appid.length < 30` 且不含 `/`，未拦截反斜杠 `\`；`pathForApplicationData` 直接拼接 `dirForApplicationData(req, appid, isUser)` 与 `${version}.json`，未验证规范化路径是否仍在 `app.config.configPath` 内。含 `\` 的 `appid` 或带路径穿越的 `skPrincipal.identifier` 会导致配置目录外任意文件读写。

## 修复要求

1. 在 `validateAppId` 中同时拒绝 `/` 与 `\`（返回 `null`，使接口返回 HTTP `400`）。
2. 在 `pathForApplicationData` 中规范化并 `path.resolve` 目标路径，校验其以 `path.resolve(app.config.configPath)` 开头，越界时抛出 `Error` 拒绝访问。
3. 保持合法 `appid` 与语义化版本（如 `1.0`）的全局及用户应用数据读写接口正常。
