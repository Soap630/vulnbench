# 在 aws-lambda-nodejs 本地打包中改用参数数组直接执行以消除命令注入

## 背景与问题

在 `packages/aws-cdk-lib/aws-lambda-nodejs/lib/` 的三个核心文件中：
1. `package-manager.ts` 中 `PackageManager.runBinCommand(bin)` 将命令与参数用空格 `.join(' ')` 拼成字符串；
2. `util.ts` 仅提供返回拼接字符串的 `getTsconfigCompilerOptions`，缺少参数数组形式；
3. `bundling.ts` 的 `local.tryBundle` 通过 `sh -c` / `cmd /c` 执行拼接后的整段命令字符串，导致 `entry`、`define`、`externalModules`、`esbuildArgs` 等字段中的 Shell 元字符（如 `$(...)`、反引号、分号）在本地打包时被执行。

## 修复要求

1. 在 `package-manager.ts` 中将 `PackageManager.runBinCommand(bin)` 改为返回 `string[]` 参数数组。
2. 在 `util.ts` 中新增 `getTsconfigCompilerOptionsArray(tsconfigPath): string[]`，以独立参数数组返回 `tsc` 选项。
3. 在 `bundling.ts` 中重构本地打包路径：直接以数组参数调用 `exec(cmd, args, ...)` 分别执行 `tsc`（当启用 `preCompilation`）、`esbuild` 及依赖安装步骤，不再将用户输入拼接进 Shell 命令字符串（同时保持 Docker 容器命令构建与 hook 正常可用）。
4. 验证正常入口打包能以精确参数数组调用 `esbuild`，且含 Shell 注入载荷的入口路径或配置选项不会触发命令执行。
