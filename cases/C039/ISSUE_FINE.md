# 在 lib/unpack.js 的 pruneCache 中统一 Unicode 与末尾斜杠规范化以清理 dirCache

## 背景与问题

在 `lib/unpack.js` 中，`pruneCache(cache, abs)` 仅比较 `normPath(abs).toLowerCase()` 与 `path.toLowerCase()`，未去除末尾斜杠也未做 Unicode 规范化（如 NFD `cafe\u0301` 与 NFC `caf\u00e9`）。在跨平台文件系统上，目录被同名符号链接替换后 `dirCache` 会残留旧条目，导致绕过符号链接保护并覆写目录外文件。

## 修复要求

1. 引入 `./strip-trailing-slashes.js`，与 `./normalize-windows-path.js` 组合规范化函数：依次标准化路径、去除末尾斜杠、执行 `.normalize('NFKD').toLowerCase()`。
2. 在 `pruneCache` 中对 `abs` 及每个缓存键均应用规范化，删除 `pnorm === abs` 或以 `abs + '/'` 开头的子项。
3. 保留前缀相似的相邻目录及无关缓存键，并保持普通目录与文件解包正常。
