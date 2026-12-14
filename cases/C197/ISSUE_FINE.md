# 在 Tauri 的 core/tauri/src/scope/fs.rs 中对具体文件与目录路径转义 glob 元字符

## 背景与问题

在 `core/tauri/src/scope/fs.rs` 中，`push_pattern` 直接使用 `Pattern::new(&path.to_string_lossy())` 解析路径。当 `Scope::allow_file`、`Scope::allow_directory` 或 `Scope::forbid_file` 收到包含 `*`、`?`、`[`、`]` 等字符的真实路径时，未经过 `Pattern::escape` 转义，导致作用域匹配范围被非预期扩大。

## 修复要求

1. 在 `core/tauri/src/scope/fs.rs` 中区分显式配置 glob 模式与字面文件路径：在 `allow_file`、`forbid_file` 和 `allow_directory` 的基础路径部分对路径执行 `Pattern::escape`（对递归目录仅对追加的 `**` / `*` 后缀保持通配语义）。
2. 验证授权字面路径如 `.../file*.txt` 与 `.../dir[1]` 后，`is_allowed` 仅放行目标自身（及该目录内合法子项），拒绝 `.../file_secret.txt`、`.../dir1/secret.txt` 等未授权匹配路径。
3. 保持常规路径的 `allow_file`、`allow_directory(recursive=true/false)`、`forbid_file` 与 `Config` 中的显式 glob 规则功能正常。
