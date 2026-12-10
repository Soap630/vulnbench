# 在 FilePage 扩展名分派前拦截 NTFS 特殊别名文件名

## 背景与问题

`engine/handlers.go` 的 `(*Config).FilePage` 直接对 `filename` 转小写后取 `filepath.Ext(lowercaseFilename)` 分派处理器。在 Windows/NTFS 等跨平台文件系统语义下，`secret.lua::$DATA`、`secret.lua.`、`secret.lua ` 仍指向 `secret.lua` 却绕过 `.lua` 扩展名匹配，导致脚本源码泄露。

## 修复要求

1. 在 `engine/handlers.go` 的 `(*Config).FilePage` 计算 `lowercaseFilename` 和 `ext` 前，提取 `base := filepath.Base(filename)`。
2. 若 `base` 含 `:`、以 `.` 结尾或以空格结尾，立即调用 `http.NotFound(w, req)` 返回 404 并退出，不泄露内容。
3. 保留普通文件（如 `hello.txt` 返回 200）及混合大小写扩展名按小写分派的正常行为。
