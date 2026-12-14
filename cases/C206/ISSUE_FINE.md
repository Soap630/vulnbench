# 在 MCPVault 的 src/pathfilter.ts 中启用大小写不敏感黑名单匹配与路径分段规范化

## 背景与问题

在 `src/pathfilter.ts` 中，`simpleGlobMatch` 使用区分大小写的 `new RegExp(regexPattern)`，且 `isIgnoredPath` 直接拿 `normalizedPath` 匹配 `ignoredPatterns`，导致以下路径绕过 `.git`/`.obsidian` 限制：
- 冗余分段：`./.git/config`、`.git//config`
- 大小写变体：`.Git/config`、`.GIT/HEAD`、`.Obsidian/app.json`
- 尾随点/空格变体：`.git./config`、`.git /config`、`.obsidian./app.json`

## 修复要求

1. 在 `src/pathfilter.ts` 的 `simpleGlobMatch` 中使用 `new RegExp(regexPattern, 'i')` 执行大小写不敏感匹配。
2. 新增路径规范化辅助方法（如 `canonicalizeForMatch`），按 `/` 拆分路径、过滤空段和 `.` 段并剥离各段尾部的 `.` 和空格，并在 `isIgnoredPath` 中同时对原始归一化路径与规范化路径匹配 `ignoredPatterns`。
3. 保证 `isAllowed` 与 `isAllowedForListing` 均拒绝上述等价绕过路径，且正常笔记路径（如 `note.md`、`notes/sub/file.md`、`gitignore-notes/file.md`）继续放行。
