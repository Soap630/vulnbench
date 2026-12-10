# 在 importStories 中改用惰性 DOMParser 替代活跃 innerHTML

## 背景与问题

`src/util/import.ts` 的 `importStories` 先在当前活跃 `document` 上执行 `document.createElement('div')` 再赋值 `nodes.innerHTML = html`。在浏览器与桌面 WebView 中，向活跃文档元素写入不可信 HTML 会触发 `<img src=x onerror=...>` 等内联事件处理器，导致 XSS。

## 修复要求

1. 修改 `src/util/import.ts` 的 `importStories`，移除 `document.createElement('div')` 及 `nodes.innerHTML = html`。
2. 改用 `new DOMParser().parseFromString(html, 'text/html').body` 在独立惰性文档中解析原始 `html`，将 `body` 节点传给后续故事与章节查询。
3. 保持输入文本不变，确保正常故事（`<tw-storydata>`）完整导入，且恶意事件标签不触发活跃文档 `innerHTML` 解析。
