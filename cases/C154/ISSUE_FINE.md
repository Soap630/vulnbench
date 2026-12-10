# 为 Vitest UI API 默认关闭对外监听时的文件写入与测试执行权限

## 背景与问题

在 `vitest` 的 WebSocket API 与本地文件系统边界（`packages/vitest/src/node/types/config.ts`、`packages/vitest/src/node/config/resolveConfig.ts`、`packages/vitest/src/api/setup.ts`）中，对外地址监听（如 `0.0.0.0`）时未区分本地与远程即开放 `saveTestFile`、`rerun`、`rerunTask` 与 `updateSnapshot`，导致远程客户端可改写文件并执行代码。

## 修复要求

1. 在 `ApiConfig` 新增 `allowWrite`/`allowExec`；在 `resolveApiServerConfig`（`resolveConfig` 透传 `parentApi`、`logger`）中，非 `middlewareMode` 且 `host` 非 `localhost`/`127.0.0.1` 时默认两者为 `false`，本地监听默认为 `true`。
2. 在 `setup` 强制校验：`saveTestFile` 需 `allowWrite`，`rerun`/`rerunTask` 需 `allowExec`，`updateSnapshot` 需两者均开；未授权时静默忽略，本地保存与重跑正常。
