# 拦截笔记软件 Mermaid 图表渲染中的 SVG 脚本与 javascript: 链接注入

## 问题描述

桌面笔记软件在渲染块中的 Mermaid 流程图时，直接将 Mermaid 引擎生成的 SVG 字符串写入页面元素的 `innerHTML`，仅对包含反斜杠的 `href`/`src` 做了零星正则替换，既未调用 SVG 净化器，也未拦截 `javascript:` 协议链接与事件处理属性，恶意笔记内容可借此触发存储型 XSS。

## 修复目标

在将 Mermaid 生成的 SVG 写入 DOM 之前统一通过 DOMPurify（或等效严格 SVG 净化流程）清除脚本、事件处理器与 `javascript:` 等危险协议链接，同时保证正常 Mermaid 流程图与矢量元素的展示不受影响。
