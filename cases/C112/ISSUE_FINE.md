# 过滤 Linux 桌面条目与 PortableApps 协议中的控制字符

## 背景与问题

`native/src/integrations/implementation/linux.rs`（`create_desktop_entry`）与 `native/src/integrations/implementation/portableapps.rs` 直接将 `enabled_protocol_handlers` 及 `shortcuts` 名称等写入 Linux `.desktop` 和 PortableApps 配置，未过滤 `\n`、`\r` 等控制字符。含换行符的值（如 `...\nExec=sh -c ...`）可注入 `Exec=` 键触发命令执行。

## 修复要求

1. 在 `native/src/utils.rs` 新增 `pub fn sanitize_string(string: &str) -> String`，过滤控制字符（`!char.is_control()`），保留普通字符与 Unicode。
2. 在 `linux.rs` 的 `create_desktop_entry` 中，对 `enabled_protocol_handlers`（`MimeType=x-scheme-handler/...;`）及快捷方式名（`[Desktop Action ...]` 的 `Name=`）等属性调用 `sanitize_string`，杜绝伪造 `Exec=` 行。
3. 在 `portableapps.rs` 中对 `enabled_protocol_handlers` 逐项调用 `sanitize_string` 后逗号拼接写入 `Associations`/`Protocols`，保持正常格式。
