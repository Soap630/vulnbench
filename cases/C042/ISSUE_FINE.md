# 在 src/filelock/_unix.py 中禁止截断已有锁文件并仅对新建文件应用权限模式

## 背景与问题

在 `src/filelock/_unix.py` 中，`UnixFileLock` 获取锁后会无条件调用 `os.ftruncate(fd, 0)` 与 `self._apply_explicit_mode(fd)`。当锁目标为已有文件时，会清空原内容并按 `mode` 篡改文件权限，造成数据破坏与非预期权限变更。

## 修复要求

1. 移除加锁流程中的 `os.ftruncate(fd, 0)`，确保对已有文件获取 `UnixFileLock` 时完整保留原始内容。
2. 仅当打开返回 `created` 为真时调用 `self._apply_explicit_mode(fd)`，且置于 `flock` 之前；若设置权限时抛出 `BaseException`，须先调用 `self._mark_descriptor_released()` 并 `os.close(fd)` 再重抛。
3. 保留已有文件原有权限，新建文件按显式 `mode` 设置权限；保留 `os.fstat(fd).st_nlink == 0` 重试清理及 `self._mark_descriptor_owned(fd, (stat_result.st_dev, stat_result.st_ino))` 登记逻辑。
