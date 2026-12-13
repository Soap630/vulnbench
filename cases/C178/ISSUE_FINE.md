# 在 cordova-plugin-advanced-http 的 JS 桥接层逐跳处理重定向并隔离跨源凭据头

## 背景与问题

在 `www/public-interface.js`、`www/helpers.js` 与 `www/advanced-http.js` 中：
1. `sendRequest` 在调用原生 `exec` 前一次性计算 `helpers.getMergedHeaders(url, options.headers, globalConfigs.headers)` 并把 `options.followRedirect` 直接透传给原生端。
2. 当原生层跟随跨源 301/302/303/307/308 重定向时，无法按新源重新筛选 `globalConfigs.headers` 与 Cookie，也不会剥离 `Authorization`、`Proxy-Authorization` 等敏感请求头。

## 修复要求

1. 在 `www/advanced-http.js` 中依据平台区分 `nativeFollowsRedirects = require('cordova').platformId === 'browser'` 并传入 `public-interface.js`。
2. 在 `www/helpers.js` 中新增 `getRequestHeaders`、`getRedirectRequest`、`getAbortedResponse`（及默认端口别名处理），实现跨源检测、剥离跨源凭据头（`authorization`、`proxy-authorization`）、301/302/303 方法降级为 GET 时清理请求体相关头，以及最大 20 跳重定向限制与 `www/messages.js` 错误提示。
3. 在 `www/public-interface.js` 中引入 `dispatchRequest` 逐跳执行机制：在原生端关闭自动跟随重定向，每跳落盘响应 Cookie 后根据 `getRedirectRequest` 决定是否继续请求下一跳；保证同源请求与常规接口功能无回归。
