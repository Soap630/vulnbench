# 在 WASI Dir::link_at 与 Dir::rename_at 中校验两端权限一致

## 背景与问题

`crates/wasi/src/filesystem.rs` 的 `Dir::link_at` 与 `Dir::rename_at` 虽检查了两端 `DirPerms::MUTATE`，但未校验 `self` 与 `new_dir` 的 `perms` 与 `file_perms` 是否相等。在 Wasm 客体 ↔ 宿主能力沙箱下，客体可将 `FilePerms::READ` 目录的只读文件硬链接或重命名到 `FilePerms::all()` 目录实现提权。

## 修复要求

1. 在 `crates/wasi/src/filesystem.rs` 的 `Dir::link_at` 执行 `hard_link` 前，校验 `self.perms != new_dir.perms || self.file_perms != new_dir.file_perms`，不等时返回 `Err(ErrorCode::NotPermitted)`。
2. 在 `Dir::rename_at` 执行 `rename` 前增加相同校验，任一权限位不等均返回 `Err(ErrorCode::NotPermitted)` 且不修改底层文件系统。
3. 保留 `DirPerms::MUTATE` 与符号链接标志校验，确保权限完全相同的目录间操作正常成功。
