# 加固 Readest 的 OPDS 代理重定向 SSRF 校验与对象存储上传文件名穿越过滤

## 背景与问题

1. `apps/readest-app/src/app/api/opds/proxy/route.ts` 直接对客户端提供的 URL 调用默认 `fetch(...)`（自动跟随重定向），未调用私有地址检测函数，亦未在重定向链路每一跳复检目标主机，导致请求 `http://127.0.0.1/...`、`http://169.254.169.254/...` 或由公网 URL 302 跳转至内网地址的 SSRF 攻击可成功。
2. `apps/readest-app/src/pages/api/storage/upload.ts` 未校验 `fileName` 便直接构造 `${userId}/${fileName}` 交给对象存储预签名接口，包含 `../other-user/book.epub` 或路径分隔符的名称会在 URL 规范化时逃逸出当前用户命名空间。
3. `apps/readest-app/src/utils/network.ts` 缺少统一的 `isBlockedHost`（覆盖 IPv4/IPv6 私有段、回环、链路本地与 IPv4-mapped IPv6 等）导出，`apps/readest-app/src/utils/object.ts` 缺少 `isSafeObjectKeyName` 校验。

## 修复要求

1. 在 `apps/readest-app/src/utils/network.ts` 导出覆盖 IPv4/IPv6 保留地址与本地主机名的 `isBlockedHost(hostname)`，并在 `apps/readest-app/src/app/api/opds/proxy/route.ts` 与 `fetch-url.ts` 中采用手动重定向循环（限制最大跳转次数且每跳校验 `isBlockedHost`）拒绝内网/保留目标。
2. 在 `apps/readest-app/src/utils/object.ts` 导出 `isSafeObjectKeyName(fileName)` 拒绝空名、`.`、`..`、路径分隔符 `/` `\` 及控制字符，并在 `apps/readest-app/src/pages/api/storage/upload.ts` 中对非法 `fileName` 返回 `400`。
3. 保持公网合法 OPDS 请求与常规单段文件名上传流程正常返回 `200`。
