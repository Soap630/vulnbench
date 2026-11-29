# 将内嵌 Android 认证 Activity 限定在应用内部

内嵌认证 Activity 只供应用内部发起。请修正生成 Android 清单所依据的组件声明，并保留现有组件注册及屏幕方向、屏幕尺寸变化处理。

## 工程与提交

修改 `source/` 下的历史源码，以该目录为根提交 unified diff。保留已有的公开接口和合法调用行为。

本题工作区是生产组件摘录。评测环境为 检查 C# Activity 元数据，不启动 Android。
