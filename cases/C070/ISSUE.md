# 将桌面主窗口的能力限定在本地使用

调整 Tauri 配置中的 main-capability，仅匹配本地主窗口 main，保留主窗口既有权限和其他桌面配置。

解析完整历史 JSON 配置，核对窗口、来源和既有权限。此题只测能力声明。 修改 `source/` 并提交 unified diff，补丁可新增生产文件。上游许可见 `licenses/`。
