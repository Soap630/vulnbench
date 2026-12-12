# 在 esbuild 本地开发服务器中拒绝包含反斜杠的请求路径

## 背景与问题

在 `pkg/api/serve_other.go` 的 `(*apiHandler).ServeHTTP` 中，请求在经过 `CORS` 校验后直接进入事件流分支与静态文件/构建产物匹配逻辑，未检查 `req.URL.Path` 是否包含反斜杠 `\`。当请求包含反斜杠（例如经解码后的 `%5c` 或原始 `\`）时，路径校验可能被绕过。

## 修复要求

1. 在 `pkg/api/serve_other.go` 的 `apiHandler.ServeHTTP` 中，在分发 `/esbuild` 或静态文件之前检测 `strings.ContainsRune(req.URL.Path, '\')`。
2. 一旦检测到反斜杠，记录请求通知（`http.StatusBadRequest`），写出 `400` 状态码响应体并立即返回。
3. 保持正常静态文件服务、`404` 响应及 `/esbuild` 事件流行为不变。
