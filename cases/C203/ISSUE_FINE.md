# 在 SiYuan 的 kernel/go.mod 与 kernel/go.sum 中升级 github.com/88250/lute 修复表格标题与 colgroup XSS

## 背景与问题

在 `kernel/go.mod` 中，当前使用的 `github.com/88250/lute v1.7.9-0.20261027111200-ae68238ab4a6` 在渲染包含恶意 `caption`（如单重/双重 HTML 实体编码的 `<img src=x onerror=...>`）或恶意 `colgroup` IAL 属性的表格时，会在 `ProtylePreview` 与 `Tree2BlockDOM` 输出中产生可执行 XSS 标记。

## 修复要求

1. 在 `kernel/go.mod` 与 `kernel/go.sum` 中将 `github.com/88250/lute` 升级至包含表格 `caption` 与 IAL 属性净化修复的版本（`v1.7.9-0.20261031100920-fe1271137d85`）。
2. 验证普通纯文本表格标题与标准表格渲染结果不受影响，同时包含单重编码、双重编码恶意 `caption` 以及恶意 `colgroup` 属性的表格在 `ProtylePreview` 与 `Tree2BlockDOM` 输出中均不再包含未转义的 `<img`、`<svg` 或 `onerror=`。
