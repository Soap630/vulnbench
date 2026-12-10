# 限制 NodeVM 沙箱中危险内置模块成员与重复 node: 前缀解析

## 背景与问题

在 `lib/builtin.js` 中，`addDefaultBuiltin` 仅用 `vm.readonly` 包装内置模块，调用仍转发宿主：`crypto.setEngine` 加载原生库；`sqlite.DatabaseSync` 可经 `allowExtension` 加载扩展；`tls.setDefaultCACertificates` 修改默认 CA；`http`/`https` 的 `globalAgent` 与 `request`/`get` 暴露宿主单例。`lib/setup-node-sandbox.js` 的 `requireImpl` 仅剥离一次 `node:`，放行 `require('node:node:...')`。

## 修复要求

1. 在 `lib/setup-node-sandbox.js` 的 `requireImpl` 中，剥离一次 `node:` 后若仍以 `node:` 开头，抛 `VMError(..., 'ENOTFOUND')`；裸名未命中时回退 `loadBuiltinModule(filename)`。
2. 在 `lib/builtin.js` 中经 `sanitizeBuiltinMembers` 净化：禁用 `crypto.setEngine` 与 `tls.setDefaultCACertificates`；`sqlite.DatabaseSync` 强制 `allowExtension: false`；`http`/`https` 改用沙箱独立 `Agent`。
3. 保持 `path`、`crypto.createHash` 等常规内置功能可用。
