# 在打包钩子中配置桌面程序的 Electron Fuses

给现有打包器注册 afterPack 钩子并加入版本范围为 ^2.0.0 的 Fuses 开发依赖。针对各平台的实际产物路径设置 V1 选项。关闭 RunAsNode、Node 环境选项和命令行调试，开启 Cookie 加密。保持原有 ASAR、V8 快照与 file 协议的兼容设置。若对应产物缺失，应跳过这一步。

在内存记录 macOS、Windows 和 Linux 三种产物路径、缺失产物的处理与八项配置，保留签名钩子。 修改 `source/` 并提交 unified diff，补丁可新增生产文件。上游许可见 `licenses/`。
