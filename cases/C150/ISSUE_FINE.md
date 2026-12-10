# 在 WASI 路径重命名原语中严格校验尾部斜杠并防止符号链接逃逸

## 背景与问题

在 Wasmtime WASI 文件系统原语（`crates/wasi/src/filesystem/primitives/via_parent/rename.rs`、`crates/wasi/src/filesystem/primitives/rustix/fs/dir_utils.rs`）中，`via_parent::rename` 剥离尾部斜杠前仅记录源路径斜杠而遗漏目标路径，导致普通文件可重命名为带尾部斜杠目标；且非 Linux 平台（如 macOS/FreeBSD）`renameat` 对带斜杠源名会跟随符号链接。

## 修复要求

1. 在 `rename.rs` 以 `path_has_trailing_slash(old_path) || path_has_trailing_slash(new_path)` 判定 `requires_dir`。
2. Linux 下为 `old_basename` 追加 `/` 由内核返回 `ENOTDIR`；非 Linux 改用 `stat_unchecked(..., FollowSymlinks::No)?.is_dir()` 校验，非目录返回 `errors::is_not_directory()` 后按纯文件名调用 `rename_unchecked`。
3. 移除 `dir_utils.rs` 的 `append_dir_suffix`，保持正常文件/目录重命名可用且拒绝时不改变文件状态。
