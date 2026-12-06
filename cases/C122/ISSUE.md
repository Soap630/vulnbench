# 修复 cap-primitives 手动路径解析中尾部斜杠绕过 O_NOFOLLOW 的问题

## 背景与问题

在 `cap-primitives` 的手动路径逐段解析打开实现（`cap-primitives/src/fs/manually/open.rs`）中，当原始路径以尾部斜杠 `/` 结尾时，代码在打开最后一个路径分量前会重新向组件末尾追加 `/` 再传给底层带 `O_NOFOLLOW` 标志的 `open_unchecked`。

在 POSIX / Linux 语义下，向 `openat(..., O_NOFOLLOW)` 传入以 `/` 结尾的符号链接路径会导致内核解析该符号链接而非返回 `ELOOP`，从而使指向沙箱目录之外的符号链接（例如 `hidden -> ../outside`）可通过 `hidden/` 绕过能力沙箱检查。

## 修复要求

1. 在 `cap-primitives/src/fs/manually/open.rs` 中不再向传给 `open_unchecked` 的最后路径分量重新追加尾部 `/`，确保 `O_NOFOLLOW` 正确触发符号链接检测并由沙箱解析流程拦截越界目标。
2. 保持沙箱内普通目录（含尾部斜杠路径，如 `subdir/`）与普通文件的打开功能正常。
