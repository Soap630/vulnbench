# 使用剥离前缀并规范化后的链接路径校验符号链接越界

## 背景与问题

在 `src/unpack.ts`（`Unpack` 类）的 `SymbolicLink` 越界检查逻辑中，虽然前序步骤已调用 `stripAbsolutePath` 剥离根/驱动器前缀并将反斜杠统一替换为 `/` 拆分出 `parts`，但在计算符号链接相对目标时仍直接将原始未处理的 `p` 传入 `path.posix.join(entryDir, p)`。当链接目标形如 `c:..\..\..\..\foo\bar` 时，`path.posix.normalize` 不会把 `c:..` 与反斜杠识别为父目录跳转，从而绕过 `resolved.startsWith('../') || resolved === '..'` 检查，最终在剥离驱动器前缀后生成逃逸出解包目录的符号链接。

## 修复要求

1. 在 `src/unpack.ts` 的符号链接越界校验中，改为使用 `path.posix.join(entryDir, parts.join('/'))` 计算 `resolved` 规范化路径，拒绝任何解析结果以 `../` 开头或等于 `..` 的越界符号链接。
2. 保持解包目录内合法的相对符号链接（例如子目录内指向同级或上级目录中目标文件的 `../target.txt`）以及普通目录与普通文件的正常解包。
