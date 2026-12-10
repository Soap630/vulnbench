# 修复搜索与补全渲染笔记图标未转义导致的 XSS

## 背景与问题

`apps/client/src/widgets/quick_search.ts` 的 `QuickSearchWidget.displayMoreResults` 与 `apps/client/src/services/note_autocomplete.ts` 的 `initNoteAutocomplete`（`templates.suggestion` 回调）直接将 `result.icon` 和 `iconClass` 拼接进 `<span class="...">` HTML 字符串，未调用 `apps/client/src/services/utils.ts` 的 `escapeHtml`。含引号等特殊字符的图标可逃逸 `class` 属性并注入事件处理器（如 `onmouseover`），引发 XSS。

## 修复要求

1. 在 `apps/client/src/widgets/quick_search.ts` 渲染搜索项时，对 `result.icon` 调用 `utils.escapeHtml(result.icon)`。
2. 在 `apps/client/src/services/note_autocomplete.ts` 渲染建议项时，对 `iconClass` 调用 `escapeHtml(iconClass)`。
3. 确保引号等 HTML 元字符被正确转义（如 `&quot;`），同时保留正常图标（如 `bx bx-note`、`bx bx-book`）、动作图标及 `highlightedNotePathTitle` 的显示。
