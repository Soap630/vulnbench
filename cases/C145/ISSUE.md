# 在解析组件文件路径前集中拦截 UNC 路径、驱动器前缀与空字节穿越模式

## 背景与问题

`streamlit` 的 `build_safe_abspath` 在调用 `os.path.realpath()` 前未先检查不安全路径模式（如 Windows UNC 路径 `\\server\share`、反斜杠、驱动器前缀 `C:` 与空字节），存在路径穿越及在 Windows 上触发 SMB SSRF 的风险。

## 修复要求

1. 新增 `lib/streamlit/path_security.py` 提供 `is_unsafe_path_pattern` 集中校验危险路径模式。
2. 在 `component_file_utils.py` 的 `build_safe_abspath` 中先调用前置安全检查再执行路径拼接与符号链接解析，同时保持合法组件资源路径解析正常。
