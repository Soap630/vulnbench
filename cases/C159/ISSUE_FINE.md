# 强化 Dulwich NTFS 路径校验并在全平台默认启用 protectNTFS 防护

## 背景与问题

1. `dulwich/index.py` 中的 `validate_path_element_ntfs(element: bytes)` 仅检查基础 `.git` 点名，未拦截：
   - 含反斜杠 `b"\"` 的路径元素（如 `.git\hooks\pre-commit`）；
   - 含冒号 `b":"` 的 NTFS 替代数据流形式（如 `.git::$INDEX_ALLOCATION`）；
   - NTFS 8.3 短名变体（`git~<digits>`，如 `git~1`）；
   - Windows 保留设备名（`con`/`prn`/`aux`/`nul`/`com1`–`com9`/`lpt1`–`lpt9`，含带扩展名或尾随空格/点的变体）。
2. `dulwich/porcelain/__init__.py`（`_get_worktree_update_config`）、`dulwich/stash.py`（`pop`）与 `dulwich/worktree.py`（`reset_index`）三处误传了带前缀的键名 `b"core.protectNTFS"` / `b"core.protectHFS"`，且默认仅在 `os.name == "nt"` 启用 NTFS 保护。

## 修复要求

1. 在 `dulwich/index.py` 的 `validate_path_element_ntfs` 中拒绝含 `b"\"`、含 `b":"`、匹配 `git~<digits>` 短名及匹配 Windows 保留设备名的路径元素。
2. 修正 `dulwich/porcelain/__init__.py`、`dulwich/stash.py`、`dulwich/worktree.py` 中的配置读取键名为 `(b"core", b"protectNTFS")` 与 `(b"core", b"protectHFS")`，并将 `protectNTFS` 的默认值改为全平台 `True`。
3. 保持普通文件名及常规目录/工作树检出与重置行为完全正常。
