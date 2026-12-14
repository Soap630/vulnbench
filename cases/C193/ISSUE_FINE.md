# 在 NiceGUI 的 nicegui/elements/upload_files.py 中统一剥离正反斜杠路径前缀

## 背景与问题

在 `nicegui/elements/upload_files.py` 的 `create_file_upload` 中，当前仅使用 `PurePosixPath(upload.filename or '').name` 提取基名。对于 `..\..\windows\evil.exe` 或 `../..\..\mixed/traversal\payload.txt` 等包含反斜杠的上传文件名，`PurePosixPath` 不会将 `\` 视为路径分隔符，从而残留路径穿越序列。

## 修复要求

1. 在 `nicegui/elements/upload_files.py` 中对 `upload.filename` 执行同时剥离 `/` 与 `\` 路径组件的文件名清洗（例如新增 `_sanitize_filename` 并在 `create_file_upload` 中调用）。
2. 确保 `../../etc/passwd`、`..\..\windows\evil.exe`、`../..\..\mixed/traversal\payload.txt` 分别清洗为 `passwd`、`evil.exe`、`payload.txt`，且空字符串与 `None` 均安全返回空字符串。
3. 保持 `SmallFileUpload` / `LargeFileUpload` 的读写行为与常规上传文件名（如 `simple.txt`）完全兼容。
