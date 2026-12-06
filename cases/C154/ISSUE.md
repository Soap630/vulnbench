# 为 Vitest UI API 默认关闭文件写入与任意执行权限（allowWrite / allowExec）

## 背景与问题

当 Vitest UI/API 服务监听对外地址时，未区分本地与非本地访问即允许通过 RPC API 执行文件保存与测试执行，导致远程页面或未授权客户端可修改本地源码并触发代码执行（CVE-2026-47429 / GHSA-5xrq-8626-4rwp）。

## 修复要求

1. 在配置解析中引入 `api.allowWrite` 与 `api.allowExec` 选项，并在非本地监听时默认关闭写入与执行权限。
2. 在 `packages/vitest/src/api/setup.ts` 中对写入/执行类 API 强制校验对应权限标志。
