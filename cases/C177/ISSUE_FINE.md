# 收紧 Pake 的 Tauri v2 能力配置并仅向已配置网页源授予运行时原生 IPC 权限

## 背景与问题

1. `src-tauri/capabilities/default.json` 静态配置了 `"remote": { "urls": ["https://*.*"] }`，导致所有 `pake` / `pake-*` webview 中打开的任意 HTTPS 页面均获得 `shell:allow-open` 及应用自定义命令的调用权限。
2. `src-tauri/build.rs` 未通过 `tauri_build::AppManifest::new().commands(...)` 为自定义命令生成显式权限白名单。
3. `src-tauri/src/app/config.rs` 缺少基于配置窗口 URL 生成精确 `RuntimeCapability` 的机制，且 `src-tauri/src/lib.rs` 在启动时未动态注册受限的远程能力。

## 修复要求

1. 从 `src-tauri/capabilities/default.json` 中移除 `"remote": { "urls": ["https://*.*"] }`，并在 `permissions` 中显式列出各 `allow-*` 自定义命令权限；同步更新 `src-tauri/build.rs` 声明全部自定义命令以生成对应权限。
2. 在 `src-tauri/src/app/config.rs` 中实现 `PakeConfig::remote_capability()`，仅针对 `url_type == "web"` 且为字面量 `http`/`https` 源（拒绝 `*`、`?`、括号、反斜杠等 URLPattern 元字符并正确转义 IPv6 冒号）的入口构造精确的运行时远程能力，并在 `src-tauri/src/lib.rs` 的 `setup` 钩子中通过 `app.add_capability(...)` 注册。
3. 同步更新 `src-tauri/src/inject/{event,fullscreen}.js` 及 `src-tauri/src/util.rs`，保证合法受信任网页源的常规交互与既有功能测试完全通过。
