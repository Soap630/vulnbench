# 限定 Pake 默认桌面权限的适用范围

默认 capability 随应用打包，供本地 Pake 主 WebView 和派生 WebView 使用。它应只对本地内容生效。请保留已有的窗口、通知、路径和链接权限，为本地页面声明下载、通知发送、徽标更新与清除、主题、缩放和 WebView 导航所需的应用命令。保持现有 capability 标识和 WebView 选择范围。

修改 `source/` 中的历史 Tauri 默认声明，以该目录为根提交 unified diff。评测读取实际 JSON 配置，范围限于随源码分发的默认 capability。

应用注册的本地权限标识为 `allow-download-file`、`allow-send-notification`、`allow-increment-dock-badge`、`allow-set-dock-badge`、`allow-clear-dock-badge`、`allow-set-dock-badge-label`、`allow-update-theme-mode`、`allow-set-zoom` 和 `allow-webview-navigate`。
