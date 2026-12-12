# 加固 Legcord 主题管理路径边界校验与附加启动参数/配置键白名单过滤

## 背景与问题

1. 在 `src/common/themes.ts` 中，`uninstallTheme`、`setThemeEnabled`、`getThemeManifest` 及主题安装等路径直接通过 `path.join(themesFolder, id)` 构造路径并调用 `fs.rmSync` / `fs.readFileSync` / `fs.writeFileSync`，未校验解析结果是否仍严格位于 `themesFolder` 之内，传入 `../victim` 会导致主题目录外的任意目录被递归删除或读取。
2. 在 `src/common/config.ts` 中，`setConfig` 与 `setConfigBulk` 未校验配置键是否属于合法已知 `Settings` 键集合，也未清洗 `additionalArguments` 中包含的危险 Chromium 开关（如 `--gpu-launcher`、`--renderer-cmd-prefix`、`--utility-cmd-prefix`、`--no-sandbox`、`--disable-web-security`、`--proxy-server` 等）。
3. 在 `src/discord/ipc.ts`、`src/common/dom.ts` 与 `src/main.ts` 中，IPC 配置写入和启动开关传递缺少对应白名单与消毒守卫。

## 修复要求

1. 新增公共路径校验与参数消毒逻辑（如 `src/common/sanitization.ts` 中的 `resolvePathUnderBaseDir` 与 `sanitizeAdditionalArguments`），并在 `src/common/themes.ts` 所有按主题 ID 或相对路径访问文件的入口强制校验目标路径位于 `themesFolder` 内部（拒绝 `..`、绝对路径、空字节及指向根目录自身）。
2. 在 `src/common/config.ts` 的 `setConfig` / `setConfigBulk` 中仅允许已知合法 `Settings` 键写入，并对 `additionalArguments` 剥离危险 Chromium 开关（同时保留常规安全开关）。
3. 在 `src/discord/ipc.ts` 与 `src/main.ts` 同步应用键白名单与危险开关过滤，确保合法主题卸载与常规配置读写保持正常。
