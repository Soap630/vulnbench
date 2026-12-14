# 在 SiYuan 的 kernel/bazaar/package.go 中为 Package.Author 字段补充 HTML 转义

## 背景与问题

在 `kernel/bazaar/package.go` 中，`sanitizePackageDisplayStrings(pkg *Package)` 仅遍历转义了 `pkg.DisplayName`、`pkg.Description` 等展示字符串，未对 `pkg.Author` 调用 `html.EscapeString`，使得包含 HTML/JS 载荷的作者名绕过内核清洗进入前端渲染链路。

## 修复要求

1. 在 `kernel/bazaar/package.go` 的 `sanitizePackageDisplayStrings` 中对 `pkg.Author` 执行 `html.EscapeString`。
2. 保持 `pkg == nil` 时的安全空处理以及 `DisplayName`、`Description` 与正常纯文本 `Author` 的原有行为不变。
