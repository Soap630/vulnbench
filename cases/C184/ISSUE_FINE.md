# 在 SiYuan 属性视图前端渲染与内核模板中对视图名称执行 HTML 转义

## 背景与问题

1. 在 `app/src/protyle/render/av/render.ts` 的 `genTabHeaderHTML` 中，标题元素文本已使用 `Lute.EscapeHTMLStr(data.name || "")`，但同一标签的 `data-title="${(data.name || "")}"` 属性未做转义，攻击者可通过双引号闭合 `data-title` 注入事件处理器或标签。
2. 在 `kernel/model/attribute_view.go` 中，`getAvNames` 直接使用 `strings.ReplaceAll(tpl, "${avName}", nodeAvName)` 且 `addAttributeViewBlock` 直接向 `util.PushMsg` 传入未转义的 `getAttrViewName(attrView)`。

## 修复要求

1. 在 `app/src/protyle/render/av/render.ts` 中将 `data-title` 属性插值修改为 `Lute.EscapeHTMLStr(data.name || "")`。
2. 在 `kernel/model/attribute_view.go` 的 `getAvNames` 与 `addAttributeViewBlock` 中对 `nodeAvName` 和 `getAttrViewName(attrView)` 调用 `util.EscapeHTML(...)`（并同步调整 `app/src/protyle/wysiwyg/transaction.ts` 避免对内核已生成 HTML 片段二次破坏）。
3. 保证常规属性视图标题、图标与编辑态属性正常输出。
