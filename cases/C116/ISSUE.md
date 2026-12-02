# 为桌面发行包声明 Electron 启动选项

请在桌面包 `package.json` 的 `build.electronFuses` 中，用 JSON 布尔值 `false` 显式关闭独立 Node 启动、通过环境变量传入 Node 选项和 Node 命令行调试。可以声明 electron-builder 26.8.1 支持的其他布尔开关。该对象之外的清单内容须与原始配置一致，包括脚本、依赖、打包钩子、macOS 硬化运行时和各平台打包目标。

修改 `source/` 中的打包配置，以该目录为根提交 unified diff。
