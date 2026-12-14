# 在 Vitest 的 mocker/utils.ts、interceptorPlugin.ts 与 browser/rpc.ts 中修复代码注入与路径归一化问题

## 背景与问题

1. `packages/mocker/src/utils.ts` 中的 `createManualModuleSource` 直接拼接 `getFactoryModule("${moduleUrl}")`、`__factoryModule__["${name}"]`、`export { __${index} as "${name}" }` 与 `resolvedModule["${name}"]`，未对 `moduleUrl` 和 `name` 转义，存在 JS 代码注入。
2. `packages/browser/src/node/rpc.ts` 在 `checkFileAccess(...)` 前及 `packages/mocker/src/node/interceptorPlugin.ts` 在 `isFileLoadingAllowed` / `readFile` 前未调用 `slash()` 归一化路径。

## 修复要求

1. 在 `packages/mocker/src/utils.ts` 的 `createManualModuleSource` 中将 `moduleUrl` 与导出 `name` 全部改为 `${JSON.stringify(...)}`。
2. 在 `packages/browser/src/node/rpc.ts` 与 `packages/mocker/src/node/interceptorPlugin.ts` 中对相关路径参数使用 `slash()` 归一化后再执行访问控制检查。
3. 验证常规模块 URL 与导出名称生成的模块可正常解析并导出对应值，而含引号/换行/语句注入的 `moduleUrl` 与导出名不再产生可执行注入代码。
