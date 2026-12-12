# 在 SiYuan Mermaid SVG 渲染管线中执行 DOMPurify 净化以阻断 javascript: 链接 XSS

## 背景与问题

在 `app/src/protyle/render/mermaidRender.ts` 的 `initMermaid` 中，渲染逻辑直接执行：
`renderElement.lastElementChild.innerHTML = mermaidData.svg.replace(/(href|src|xlink:href)\s*=\s*["']\\/gi, ...)`。
该正则仅匹配以反斜杠开头的链接，完全放行 `href="javascript:alert(1)"`、`xlink:href="javascript:..."` 以及内联事件处理器，导致打开恶意文档时触发存储型 XSS。

## 修复要求

1. 在 `app/src/protyle/render/mermaidRender.ts` 中，在将 `mermaidData.svg` 写入 `renderElement.lastElementChild.innerHTML` 前，调用 `window.DOMPurify.sanitize(svg, ...)`（保留必要 SVG/HTML 图形标签并禁用危险协议与脚本）以及 `javascript:` 链接拦截。
2. 同步调整 `app/src/types/index.d.ts` 中 `DOMPurify.sanitize` 的可选配置参数类型定义。
3. 确保常规不含恶意链接与脚本的 Mermaid SVG 仍完整写入目标渲染容器。
