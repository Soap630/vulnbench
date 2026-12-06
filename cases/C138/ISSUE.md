# 当路径不再是目录时从 dirCache 清除缓存以防止符号链接覆盖越界

## 背景与问题

`node-tar` 的 `Unpack` / `UnpackSync` 使用 `dirCache` 记录已校验为安全目录的路径。若恶意 tar 归档先创建目录 `x`，再在同一路径 `x` 上创建指向其他目录的符号链接，随后提取 `x/file`，旧版本未在解包非目录条目时清理 `dirCache` 中的 `x` 及其子路径，导致后续提取误以为 `x` 仍是可信目录并穿透符号链接写入任意位置（CVE-2021-37701 / GHSA-9r2w-394v-53qc）。

## 修复要求

1. 在 `lib/unpack.js` 的 `Unpack[CHECKFS2]` 与 `UnpackSync[CHECKFS]` 中，当 `entry.type !== 'Directory'` 时，从 `this.dirCache` 删除等于 `entry.absolute` 或以其为前缀（`/` 或 `\` 分隔）的缓存项。
2. 保持正常目录与文件解包行为不变，阻止通过符号链接提取子文件。
