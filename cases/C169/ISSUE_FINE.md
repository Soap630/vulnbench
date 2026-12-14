# 加固 EdgeEver 桌面端本地资源响应头、窗口导航凭据拦截、归档解压边界与可信 ACP 路径校验

## 受影响模块
- `apps/desktop/src/main/resource-url.mjs`
- `apps/desktop/src/main/window-open-policy.mjs`
- `apps/desktop/src/main/wechat-chat-archive.mjs`
- `apps/desktop/src/main/acp-path-store.mjs`（新增可信路径校验与存储模块）

## 漏洞成因与具体要求
1. **资源响应头加固（`resource-url.mjs`）**：
   - `cachedResourceResponse` 当前直接透传调用方提供的 `Content-Type`，且缺少 `X-Content-Type-Options: nosniff`、`Content-Security-Policy: default-src 'none'; sandbox` 及非内联类型的 `Content-Disposition: attachment`。
   - 需提供 `resourceResponseHeaders(contentType, disposition)` 并在 `cachedResourceResponse` 中使用，仅对白名单图片/音视频/PDF 类型允许内联，其余类型（如 `text/html`、`image/svg+xml`）降级为 `application/octet-stream` 并强制下载。
2. **窗口导航与打印预览策略（`window-open-policy.mjs`）**：
   - `isAllowedPrintPreviewUrl` 未拒绝包含 `username` 或 `password` 的 URL；此外缺少应用主导航校验函数 `isAllowedAppNavigation(targetUrl, appUrl)`。
   - 需拒绝任何带用户凭据信息的 URL，并对协议（`file:`、`http:`、`https:`、`edgeever-app:`）及主机/端口/路径实施严格匹配。
3. **归档 ZIP 解压边界（`wechat-chat-archive.mjs`）**：
   - `readZipEntries` 对 `method === 0`（STORE）条目未校验 `compressedSize === expandedSize`，对 DEFLATE 条目调用 `inflateRawSync` 时未传入 `maxOutputLength` 限制且未将底层解压异常统一包装为 `WeChatArchiveError("invalid")`。
4. **可信 ACP 可执行路径校验（`acp-path-store.mjs`）**：
   - 需导出 `validateTrustedAcpPath(filename, { excludedRoot })` 与 `createAcpPathStore(filename)`：通过 `realpath` 解析真实路径，拒绝位于 `excludedRoot` 内的文件，校验目标为常规文件，并在非 Windows 平台上检查目标文件及其所有父目录均不可被组/其他用户写入（`mode & 0o022`）。
