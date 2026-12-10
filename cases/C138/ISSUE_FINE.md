# 当路径不再是目录时从 dirCache 清除缓存以防止符号链接越界写入

## 背景与问题

在 `node-tar` 归档解包实现（`lib/unpack.js`）中，`Unpack` 与 `UnpackSync` 使用 `this.dirCache` 缓存已校验目录的绝对路径。当恶意归档先创建目录 `x`，再在同一路径创建指向外部目录的符号链接 `x` 并解包 `x/file` 时，`Unpack[CHECKFS2]` 与 `UnpackSync[CHECKFS]` 未在解包非目录条目时清理 `dirCache` 中的 `x` 及其子路径，导致后续写入穿透符号链接逃逸目标目录（`/` 与 `\` 分隔符均受影响）。

## 修复要求

1. 在 `lib/unpack.js` 的 `Unpack[CHECKFS2]`（异步）与 `UnpackSync[CHECKFS]`（同步）中，当 `entry.type !== 'Directory'` 时遍历 `this.dirCache.keys()`，删除等于 `entry.absolute` 或以 `entry.absolute + '/'`、`entry.absolute + '\\'` 为前缀的缓存项。
2. 同步与异步解包均须阻止通过符号链接在目标目录外创建文件，同时保持正常目录与文件解包行为不变。
