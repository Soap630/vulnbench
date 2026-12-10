# 修复 isParentDirectory 在 POSIX 路径上错误忽略大小写的问题

## 背景与问题

`packages/internal-helpers/src/path.ts` 的 `isParentDirectory(parentPath, childPath)` 在规范化路径时无条件调用 `.toLowerCase()`。在区分大小写的 POSIX 文件系统上，这会将 `/app/DIST/secret.txt` 误判为 `/app/dist` 的子路径，导致图像服务等目录边界检查失效。

## 修复要求

1. 在 `packages/internal-helpers/src/path.ts` 中识别 Windows 盘符绝对路径（`^[a-zA-Z]:[\\/]`），仅当 `parentPath` 与 `childPath` 均为 Windows 盘符路径时才执行 `.toLowerCase()` 大小写折叠。
2. 对 POSIX 路径及混用风格路径保持精确大小写比较，大小写不匹配时返回 `false`。
3. 保留 `slash()` 与 `appendForwardSlash()` 语义：同一路径、同前缀兄弟目录返回 `false`，合法 POSIX 子路径和 Windows 大小写变体子路径返回 `true`。
