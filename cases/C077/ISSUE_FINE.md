# 在 qt/aqt/mediasrv.py 按来源区分集合与扩展媒体并强制沙箱 CSP

## 背景与问题

`qt/aqt/mediasrv.py` 的 `_handle_local_file_request` 对所有本地文件统一返回宽松头 `connect-src https: wss: blob: data:`，未区分不可信集合媒体与已登记扩展文件，使集合内 HTML/SVG 可在 WebView 运行脚本。

## 修复要求

1. 在 `LocalFileRequest` 新增 `untrusted: bool = True`；匹配 `manager._web_exports` 返回扩展请求时设 `untrusted=False`。
2. 定义 `UNTRUSTED_MEDIA_CSP`，包含 `default-src 'none'`、`script-src 'none'`、`connect-src 'none'`、`object-src 'none'`、`frame-src 'none'`、`child-src 'none'`、`base-uri 'none'`、`form-action 'none'` 与 `sandbox`。
3. 仅在 `request.untrusted` 为真时设置该 CSP；扩展导出响应不附加沙箱 CSP，保留 200 响应、缓存 `max_age` 与缺失提示。
