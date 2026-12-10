# 修复 gradio/utils.py 中 is_allowed_file 排除清单区分大小写的问题

## 背景与问题

`gradio/utils.py` 的 `is_allowed_file()` 直接调用 `is_in_or_equal(path, blocked_path)` 检查 `blocked_paths`。当目标路径与 `blocked_paths` 仅大小写不同（如 `SecretDir` 与 `secretdir`）时无法命中黑名单，请求会继续落入 `allowed_paths` 被放行，在大小写不敏感文件系统上构成 ACL 绕过。

## 修复要求

1. 修改 `gradio/utils.py` 中 `is_allowed_file()` 的黑名单判断，在调用 `is_in_or_equal()` 时将 `path` 与 `blocked_path` 均转为小写字符串（`str(path).lower()`、`str(blocked_path).lower()`）。
2. 确保无论路径大小写如何变化，命中排除清单时优先返回 `(False, "in_blocklist")`。
3. 保持允许目录内非排除文件返回 `(True, "allowed")` 及接口原有返回元组格式不变。
