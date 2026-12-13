# 在 FH6-HorizonTuner 的 tauri.conf.json 与 lib.rs 中隔离 overlay 窗口能力并校验主窗口 IPC 身份

## 背景与问题

1. 在 `frontend/src-tauri/tauri.conf.json` 中，`app.security.capabilities` 的 `main-capability` 同时将 `"windows"` 配置为 `["main", "overlay"]` 并设置了 `"remote": { "urls": ["http://127.0.0.1:*", "http://localhost:*"] }`，将 `updater:default`、`process:default`、`core:window:*` 等高危权限暴露给加载自定义 HUD 的 `overlay` 窗口。
2. 在 `frontend/src-tauri/src/lib.rs` 中，多项后端管理与窗口控制 Tauri IPC 命令未检查调用窗口标签（`window.label() == "main"`），缺乏纵深防御。

## 修复要求

1. 在 `frontend/src-tauri/tauri.conf.json` 中将 `main-capability` 的 `"windows"` 收紧为 `["main"]`，并移除 `"remote"` 宽泛回环来源规则。
2. 在 `frontend/src-tauri/src/lib.rs` 中添加主窗口身份校验辅助函数（如 `require_main_window` / `require_main_app_handle`），在所有特权 IPC 命令入口验证调用者标签为 `"main"`，拒绝来自 `overlay` 或其他窗口的调用。
3. 保证主窗口的常规 IPC 调用及 `frontend/src-tauri` 编译与单元测试完全通过。
