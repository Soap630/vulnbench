# 在 WAMR libc_uvwasi_wrapper.c 的 wasi_path_symlink 中先校验 old_path 防止沙箱逃逸

## 背景与问题

在 `core/iwasm/libraries/libc-uvwasi/libc_uvwasi_wrapper.c` 中，`wasi_path_symlink` 在检查 `uvwasi` 非空后直接调用 `uvwasi_path_symlink(uvwasi, old_path, old_path_len, fd, new_path, new_path_len)`。由于 `uvwasi_path_symlink` 不校验 `old_path` 是否逃逸出预打开目录 `fd`，Wasm guest 可创建指向 `/etc/passwd` 或 `../../host_secret` 的越界符号链接。

## 修复要求

1. 在 `core/iwasm/libraries/libc-uvwasi/libc_uvwasi_wrapper.c` 的 `wasi_path_symlink` 中，调用 `uvwasi_path_symlink` 之前先通过 `uvwasi_path_filestat_get(uvwasi, fd, UVWASI_LOOKUP_SYMLINK_FOLLOW, old_path, old_path_len, &filestat)` 触发 `uvwasi__resolve_path()` 校验 `old_path` 合法性；若返回非零错误码则立即返回该错误码。
2. 保证在沙箱目录内指向已存在合法文件的相对符号链接仍可正常创建，而越界绝对路径或 `../` 逃逸目标均被拒绝。
