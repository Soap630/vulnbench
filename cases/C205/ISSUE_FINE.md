# 在 ElectronCapture 中新增 afterPackHook.js / setFuses.js 并在 package.json 中挂载 afterPack 熔丝加固

## 背景与问题

当前仓库的 `package.json` 未在 `build` 配置中声明 `afterPack` 钩子，缺少调用 `@electron/fuses` 对产出二进制执行 `flipFuses` 的脚本，致使成品客户端保留了 `RunAsNode`、`EnableNodeOptionsEnvironmentVariable` 与 `EnableNodeCliInspectArguments` 等危险默认熔丝。

## 修复要求

1. 新增 `setFuses.js`，使用 `@electron/fuses` 的 `flipFuses` 对目标二进制配置 `FuseVersion.V1`，禁用 `RunAsNode`、`EnableNodeOptionsEnvironmentVariable` 与 `EnableNodeCliInspectArguments`，并启用 `EnableCookieEncryption`。
2. 新增 `afterPackHook.js`，根据 `context.electronPlatformName`（Linux/macOS/Windows）定位 `appOutDir` 中的 Electron 二进制并调用 `setFuses`。
3. 在 `package.json` 的 `build` 配置中注册 `"afterPack": "./afterPackHook.js"` 并在 `devDependencies` 中声明 `@electron/fuses`。
