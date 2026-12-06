# 在渲染 SVG Artifact 前使用 DOMPurify 清理脚本与事件处理器以防止 XSS

## 背景与问题

`lobe-chat` 的 `SVG.tsx` 渲染器直接将未经清理的 SVG 内容注入 DOM，导致恶意 SVG 中的 `<script>`、`<embed>`、`<object>` 标签以及 `onload`/`onerror`/`onclick` 等事件属性被执行，引发存储型/反射型 XSS（CVE-2025-59417 / GHSA-m79r-r765-5f9j）。

## 修复要求

1. 在 `packages/utils/src/client/sanitize.ts` 实现并导出 `sanitizeSVGContent`，使用 `DOMPurify` 按 SVG profile 过滤危险标签与事件属性。
2. 在 `src/features/Portal/Artifacts/Body/Renderer/SVG.tsx` 渲染前调用 `sanitizeSVGContent`。
