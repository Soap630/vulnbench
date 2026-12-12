# 在未配置 AppManifest 时仍对远程来源的 Tauri 自定义 IPC 命令强制执行 ACL 校验

## 背景与问题

在 `crates/tauri/src/webview/mod.rs` 的 `Webview::on_message` 中，ACL 拒绝条件写作：
`if (plugin_command.is_some() || has_app_acl_manifest) && request.cmd != FETCH_CHANNEL_DATA_COMMAND && invoke.acl.is_none()`。
当应用未定义 `AppManifest`（`has_app_acl_manifest == false`）且调用的不是插件命令（`plugin_command.is_none()`）时，即使请求来自远程来源（`!is_local`，例如 `https://untrusted.example`），该分支也被跳过，直接执行了本应仅限本地来源调用的自定义 IPC 命令。

## 修复要求

1. 在 `crates/tauri/src/webview/mod.rs` 的 IPC ACL 检查条件中纳入 `!is_local`（即 `(plugin_command.is_some() || has_app_acl_manifest || !is_local)`），确保任何非本地来源调用自定义命令在缺少匹配远程 `acl` 时均被拒绝。
2. 保持本地应用来源（`is_local == true`）在无 `AppManifest` 时调用自定义命令以及已授权远程能力的命令正常工作。
