# 在 StaticFiles.lookup_path 拼接路径前拒绝根路径名称

## 背景与问题

`starlette/staticfiles.py` 的 `StaticFiles.lookup_path(self, path: str)` 直接遍历 `self.all_directories` 调用 `os.path.join(directory, path)`。当 `path` 以 `/`（POSIX/Windows）或 `\`（Windows）开头时，`os.path.join` 会丢弃 `directory`，导致逃逸静态目录读取任意文件。

## 修复要求

1. 在 `StaticFiles.lookup_path` 入口、遍历 `self.all_directories` 和调用 `os.path.join` 前检查 `path.startswith(("/", "\\"))`。
2. 命中上述前缀时立即返回 `("", None)`，不触发路径拼接或文件系统查询。
3. 保留普通相对路径（如 `hello.txt`）的多目录查询顺序、`self.follow_symlink` 解析逻辑及正常 ASGI 200 响应。
