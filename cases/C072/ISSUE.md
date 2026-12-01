# 在 JupyterLab Desktop 打包时设置运行选项

在现有构建清单中注册 afterPack 钩子和版本范围为 ^2.1.1 的 Fuses 开发依赖。V1 配置应关闭 Node 执行、Node 环境和命令行调试，开启 Cookie 加密。仅 macOS 重置临时签名。Linux 优先使用配置的可执行名称，其次使用包名，最后使用产品名。缺失产物应报错。

用内存产物目录验证实际调用路径、Linux 回退顺序、缺失错误及三端的打包策略。 修改 `source/` 并提交 unified diff，补丁可新增生产文件。上游许可见 `licenses/`。
