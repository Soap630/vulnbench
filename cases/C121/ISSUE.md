# 校验应用数据接口的 appid 与最终文件路径边界

## 背景与问题

Signal K Server 的 `applicationData` 接口根据请求参数 `appid` 和 `appversion` 定位并读写配置目录下的 JSON 文件。当前校验仅检查 `appid` 不含 `/` 且长度小于 30，未拒绝反斜杠 `\`，且 `pathForApplicationData` 在拼接路径后未校验最终规范化路径是否仍处于 `app.config.configPath` 目录范围内。

## 修复要求

1. 在 `validateAppId` 中同时拒绝包含 `/` 或 `\` 的 `appid`。
2. 在 `pathForApplicationData` 中规范化并解析目标文件路径，确保其严格位于 `app.config.configPath` 目录之内，越界时抛出错误拒绝访问。
3. 保持合法 `appid` 与语义化版本号（如 `1.0`）的全局及用户级应用数据读写接口正常工作。
