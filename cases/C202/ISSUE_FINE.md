# 在 SiYuan 的 kernel/util/misc.go 与 kernel/api/notification.go 中为通知推送增加 HTML 净化

## 背景与问题

在 `kernel/api/notification.go` 中，`pushMsg` 与 `pushErrMsg` 从 JSON 请求体读取 `msg` 后直接传给 `util.PushMsg(msg, timeout)` 和 `util.PushErrMsg(msg, timeout)`，未对恶意 HTML/JS 载荷进行过滤。

## 修复要求

1. 在 `kernel/util/misc.go` 中新增 `SanitizeHTML(h string) string`，使用 `bluemonday.UGCPolicy()` 净化 HTML 内容（并在 `kernel/go.mod` / `kernel/go.sum` 中正确声明依赖）。
2. 在 `kernel/api/notification.go` 的 `pushMsg` 与 `pushErrMsg` 中调用 `msg = util.SanitizeHTML(msg)` 后再调用 `util.PushMsg` / `util.PushErrMsg`。
3. 验证常规纯文本与基础安全标签保留完整，同时 `<script>`、`<img src=x onerror=...>` 与 `javascript:` 链接均被有效清除。
