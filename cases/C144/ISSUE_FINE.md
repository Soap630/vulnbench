# 在渲染 SVG Artifact 前使用 DOMPurify 清理脚本与事件处理器以防止 XSS

## 背景与问题

在 `lobe-chat` 前端渲染边界（`src/features/Portal/Artifacts/Body/Renderer/SVG.tsx`）中，`SVGRenderer` 直接将原始 `content` 传入 `dangerouslySetInnerHTML` 及 SVG 下载 Blob，导致恶意 SVG 中的 `<script>`、`<embed>`、`<object>` 与 `onload`/`onerror`/`onclick` 等事件属性被执行，引发 XSS。

## 修复要求

1. 新增 `packages/utils/src/client/sanitize.ts` 实现 `sanitizeSVGContent` 并在 `packages/utils/src/client/index.ts` 导出；使用 `DOMPurify.sanitize` 配置 SVG profile（`svg`、`svgFilters`）与 `KEEP_CONTENT: false`，禁用 `script`/`embed`/`object`/`link`/`style` 标签及 `on*` 事件属性。
2. 在 `SVG.tsx` 渲染与 Blob 导出前调用 `sanitizeSVGContent(content)`，同时保留合法 SVG 元素与图形属性。
