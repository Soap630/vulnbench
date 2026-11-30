# 限定 Android 生物识别 Activity 的注册范围

用于显示认证界面的 BiometricActivity 应在 Android 注册声明中显式设为不导出，仅在应用内启动。保留 Android 平台中的原 Activity 名称、透明主题和插件需要的生物识别权限，使正常的应用内认证配置继续有效。

## 工程与提交

修改 `source/` 下的历史源码，以该目录为根提交 unified diff。

本题评测范围为解析历史 Cordova plugin.xml 中注入 Android 应用清单的配置。
