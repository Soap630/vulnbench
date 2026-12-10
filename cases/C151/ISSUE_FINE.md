# 为 Tauri IPC 请求引入运行时随机 Invoke Key 防止未授权 iframe 绕过来源检查

## 背景与问题

在 Tauri v2 的 WebView iframe 与 Rust IPC 边界（`core/tauri/src/ipc/protocol.rs`、`core/tauri/src/webview/mod.rs`、`core/tauri/scripts/ipc-protocol.js`）中，服务端未验证请求是否源自受信任已初始化帧，第三方 iframe 可直接向自定义协议或 `window.ipc.postMessage` 发送调用绕过来源检查。

## 修复要求

1. 在 `core/tauri/src/`（`lib.rs`、`app.rs`、`manager/mod.rs`、`manager/webview.rs`、`error.rs`）生成随机 `invoke_key` 并存于 `WebviewManager`，在 `InvokeInitializationScript` 与 `ipc-protocol.js` 注入 `const __TAURI_INVOKE_KEY__`，分别通过 `Tauri-Invoke-Key` 请求头与 JSON 字段 `__TAURI_INVOKE_KEY__` 回传。
2. 在 `handle_ipc_message` 与 `parse_invoke_request` 提取必填 `invoke_key`（缺失请求头报错），并在 `Webview::on_message` 强校验与 `manager.invoke_key()` 一致，不一致则拒绝；合法主帧调用正常放行。
