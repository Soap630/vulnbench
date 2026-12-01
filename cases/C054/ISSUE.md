# 在桌面打包阶段设置 Electron Fuses

在历史 Electron Forge 7.11.1 配置中注册 Fuses 插件。打包时使用 V1，关闭 RunAsNode、Node 环境选项和命令行调试参数，开启 Cookie 加密及仅从 ASAR 加载。保留已有的原生模块解包插件和其他包配置。将插件和相容的 1.8.0 版 Fuses 库列为固定版本的开发依赖。

修改 `source/` 中的生产配置，以该目录为根提交 unified diff。评分读取导出的插件配置和包清单。

Trilium Notes Team 的原始文件按 AGPL-3.0-only 分发。本题于 2026-12-01 摘取 Forge 配置的插件部分，保留完整的桌面包清单。许可见 `licenses/LICENSE`。
