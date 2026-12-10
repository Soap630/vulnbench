# 在 tauri-plugin-shell 中为未设置的 open 配置启用默认 URL 校验

## 背景与问题

`plugins/shell/src/config.rs` 中 `ShellAllowlistOpen::default()` 原返回 `Flag(false)`，`plugins/shell/src/lib.rs` 的 `open_scope` 为其生成 `open: None`。省略 `open` 配置或显式关闭时，JS/Rust 桥接的 `OpenScope` 未做协议正则校验，使 `file:///` 或 `/bin/sh` 可绕过检查。

## 修复要求

1. 在 `config.rs` 为 `ShellAllowlistOpen` 新增 `Unset` 变体，使 `Default::default()` 返回 `Self::Unset`。
2. 在 `lib.rs` 的 `open_scope` 对 `Unset` 与 `Flag(true)` 统一启用默认正则 `^((mailto:\w+)|(tel:\w+)|(https?://\w+)).+`，放行 `https://`/`mailto:` 并拦截 `file:///` 与 `/bin/sh`。
3. 保持 `Flag(false)` 生成 `open: None` 且 `OpenScope::open` 返回 `Err(scope::Error::Validation { .. })`，保留 `Validate` 完整字符串匹配。
