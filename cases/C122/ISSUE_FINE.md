# 修复 cap-primitives 手动路径解析中尾部斜杠绕过 O_NOFOLLOW 的问题

## 背景与问题

在 `cap-primitives/src/fs/manually/open.rs`（`Context` 实现）中，手动逐段打开路径时，若当前已处理到最后一个组件（`self.components.is_empty()`）且原始路径带有尾部斜杠（`self.trailing_slash`），代码会构造 `use_path` 并向组件末尾重新追加 `"/"`，随后传给带 `FollowSymlinks::No`（`O_NOFOLLOW`）的 `open_unchecked`。在 POSIX/Linux 下，向 `openat(..., O_NOFOLLOW)` 传入以 `/` 结尾的符号链接（如 `hidden/` 指向 `../outside`）会导致内核跟随该符号链接而非返回 `ELOOP`，从而突破能力沙箱隔离。

## 修复要求

1. 在 `cap-primitives/src/fs/manually/open.rs` 中移除向末段路径重新拼接 `"/"` 的逻辑，直接将 `one.as_ref()` 传入 `open_unchecked`，确保 `O_NOFOLLOW` 正常触发符号链接检测并使指向沙箱外的 `hidden/` 等请求返回 `Err`。
2. 保持沙箱内普通文件（如 `sub/ok.txt`）与合法子目录（包括带尾部斜杠的 `sub/`）在调用 `open` 时正常成功打开。
