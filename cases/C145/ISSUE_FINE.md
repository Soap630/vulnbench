# 在解析组件文件路径前集中拦截 UNC 路径、驱动器前缀与空字节穿越模式

## 背景与问题

在 `streamlit` 组件文件服务与跨平台路径边界（`lib/streamlit/web/server/component_file_utils.py`）中，`build_safe_abspath` 直接拼接 `relative_url_path` 并调用 `os.path.realpath()`。含空字节、UNC 路径（`\\server\share`/`//server/share`）、Windows 驱动器前缀（`C:`）或反斜杠绝对路径的输入在 Windows 上会触发 SMB SSRF，在 Linux 上则被误放行。

## 修复要求

1. 新增 `lib/streamlit/path_security.py` 实现 `is_unsafe_path_pattern`，跨平台统一拦截 `\x00`、`\\`/`//` 开头 UNC 路径、驱动器前缀（如 `C:foo`）、`\`/`/` 开头绝对路径、`os.path.isabs` 及 `..` 穿越段。
2. 在 `component_file_utils.py` 的 `build_safe_abspath` 调用 `os.path.realpath()` 前先执行 `is_unsafe_path_pattern`，不安全时直接返回 `None`（不抛 `ValueError`），合法相对路径正常解析。
