# 统一清理 API 上下文三处上传文件名的反斜杠与控制字符

## 背景与问题

`pkg/modules/api/context.go` 中普通表单、流式表单与字段索引三处逻辑均直接调用 `norm.NFC.String(filepath.Base(...))`。在 Linux 上 `filepath.Base` 仅识别 `/` 而不识别 Windows 的 `\`，导致含反斜杠遍历（如 `..\..\evil.pdf`）或控制字符（`< 0x20`、`0x7f`）的文件名未经净化即进入 `ctx.files`。

## 修复要求

1. 在 `pkg/modules/api/context.go` 中实现 `sanitizeFilename(name string) string`，并替换 `newContext` 流程三处 `norm.NFC.String(filepath.Base(...))` 调用。
2. `sanitizeFilename` 需同时按 `/` 与 `\` 截取末级名称，剔除控制字符（`r < 0x20 || r == 0x7f`），再执行 `norm.NFC.String`。
3. 正常文件名（如 `report.pdf`）原样存入 `ctx.files`；含反斜杠遍历或控制字符的名称净化为不含 `/`、`\`、`..` 及控制字符的末级名称。
