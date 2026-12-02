# 为桌面发行包声明 Electron 启动选项

桌面发行包须在 electron-builder 的构建清单中显式关闭独立 Node 启动、通过环境变量传入 Node 选项和 Node 命令行调试三项开关。保留桌面程序入口、应用标识，以及同时面向 x64 和 arm64 的 macOS DMG 打包目标。

解析桌面包的生产 JSON 清单，核对三个布尔开关、程序入口、应用标识和 macOS 的 DMG 架构集合。修改 `source/` 中的打包配置，以该目录为根提交 unified diff。
