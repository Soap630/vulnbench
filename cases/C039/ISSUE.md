# 桌面应用打包后写入 Electron 安全开关

将桌面版的加固步骤接入 electron-builder 的 afterPack。应为当前平台打包出的 Electron 应用关闭 RunAsNode、Node 环境选项及命令行调试，启用 Cookie 加密。macOS 需请求重设临时签名。保留应用标识和原有打包目标，并声明钩子使用的 fuse 库。评分检查发给打包工具的配置，使用内存产品目录，无须下载或启动 Electron。

修改 `source/` 下的历史源码及所需的钩子，以该目录为根提交 unified diff。
