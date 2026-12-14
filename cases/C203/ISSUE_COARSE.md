# 修复桌面笔记应用渲染表格标题与列组属性时因底层解析库缺陷导致的存储型 XSS 漏洞

## 问题描述

桌面笔记应用后端内核依赖 Markdown/Kramdown 解析与渲染引擎将笔记抽象语法树转换为前端编辑器与预览 DOM（`ProtylePreview` / `Tree2BlockDOM`）。当前锁定的底层解析库版本在处理表格节点的 `caption`（标题）与 `colgroup`（列组）Kramdown IAL 属性时，存在 HTML 实体重复解码与属性值未严格转义的问题：攻击者可在同步或分享的笔记表格属性中植入经单重或双重编码的 `<caption><img src=x onerror=...></caption>` 或畸形 `colgroup` 属性，在受害者桌面客户端渲染该笔记时执行任意 JavaScript。

## 修复目标

升级后端内核依赖的 Markdown 解析引擎至已修复表格标题与 IAL 属性转义缺陷的安全版本（更新 `go.mod` 与 `go.sum`），使预览与块 DOM 输出中不再出现未转义的恶意 HTML 标签或事件处理器，同时保证普通纯文本表格标题与合法列宽渲染功能完全正常。
