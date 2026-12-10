# 校验屏幕共享活动生命周期并限制桌面源缩略图尺寸

## 背景与问题

`screensharing/main.js` 中 `ScreenShareMainHook` 将 `SCREEN_SHARE_GET_SOURCES` 路由直接交给 `desktopCapturer.getSources(opts)`，未检查 `this._pendingGdmRequests` 是否存在用户发起的待处理 `getDisplayMedia` 请求；同时 `screensharing/bridge.js` 的 `sanitizeSourceOptions(options)` 未对 `thumbnailSize` 宽高做边界裁剪。

## 修复要求

1. 在 `screensharing/main.js` 的 `ScreenShareMainHook` 中通过门控方法（如 `_getSources(opts)`）处理 `SCREEN_SHARE_GET_SOURCES`：当 `this._pendingGdmRequests.size === 0` 时返回 `Promise.reject(new Error(...))`，不得调用 `desktopCapturer.getSources`。
2. 确保在活跃的 `getDisplayMedia` 选择流程中可正常枚举候选来源，待处理请求清空或清理后重新拒绝访问。
3. 在 `screensharing/bridge.js` 的 `sanitizeSourceOptions(options)` 中裁剪 `thumbnailSize` 的 `width`/`height`：非有限值或 `<= 0` 转为 `0`，正值向下取整并限制不超过 `320` 像素，保留 `[0, 320]` 内合法整数不变。
