# 为 Tauri IPC 请求引入运行时随机 Invoke Key 防止未授权 iframe 绕过来源检查

## 背景与问题

Tauri v2 的 IPC 协议处理器未校验请求是否源自已初始化的受信任帧，嵌入主窗口的第三方 iframe 可直接向自定义 IPC 协议或 `window.ipc.postMessage` 发送调用以绕过来源限制（GHSA-57fm-592m-34r7）。

## 修复要求

1. 为 `WebviewManager` 生成运行时随机 `invoke_key`，并注入初始化脚本与 `ipc-protocol.js`（作为 `Tauri-Invoke-Key` 请求头及 `__TAURI_INVOKE_KEY__` 字段）。
2. 在 `core/tauri/src/ipc/protocol.rs` 与 `Webview::on_message` 中强校验传入 key 与运行时 `invoke_key` 一致。
