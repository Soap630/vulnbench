# 修复 core/tauri/src/scope/fs.rs 中 require_literal_leading_dot 平台默认值颠倒的问题

## 背景与问题

`core/tauri/src/scope/fs.rs` 中 `Scope::for_fs_api()` 在未显式配置 `require_literal_leading_dot` 时，条件编译默认分支被写反：`#[cfg(unix)]` 返回 `false` 而 `#[cfg(windows)]` 返回 `true`。这导致在 Linux/macOS 上使用通配范围（如 `/root/**`）时，`.env`、`.ssh/id_rsa`、嵌套 `.secret` 等点文件默认被放行。

## 修复要求

1. 在 `core/tauri/src/scope/fs.rs` 的 `Scope::for_fs_api()` 中修正 `require_literal_leading_dot` 未显式设置时的默认分支：`#[cfg(unix)]` 返回 `true`，`#[cfg(windows)]` 返回 `false`。
2. 保持显式配置分支（`require_literal_leading_dot: Some(require)`）在所有平台上优先遵守用户设置。
3. 确保 Unix 默认配置下通配目录拒绝根级与嵌套点文件/点目录，同时允许该目录内普通非隐藏文件并拒绝范围外路径。
