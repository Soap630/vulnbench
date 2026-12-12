# 限制 CycloneDX npm 运行器仅以无 Shell 方式经由 Node 执行合法 JS 脚本

## 背景与问题

在 `src/npmRunner.ts` 的 `NpmRunner` 中：
1. `#makeNpmRunner` 在 `npm_execpath` 指向非 `.js`/`.cjs`/`.mjs` 文件时，会落入直接调用 `execFileSync(execPath, args, options)`（或在 Windows 下经 `cmd.exe /c`）的分支，允许通过环境变量触发任意二进制或脚本执行。
2. 即使命中 JS 脚本分支，调用 `execFileSync(nodeExecPath, ['--', execPath, ...args], options)` 时也未显式覆盖 `shell: false`，若调用方传入 `options.shell = true` 仍会引入 Shell 解释风险。
3. 系统 npm 探测分支通过 `which npm` 返回的可能是包装脚本或二进制，难以统一经 Node 解释器直接执行。

## 修复要求

1. 校验最终解析出的 npm 入口路径必须匹配 `/\.[cm]?js$/`（否则抛出异常拒绝执行），不再直接执行非 JS 可执行文件或通过 `cmd.exe` 启动。
2. 统一通过 `execFileSync(nodeExecPath, ['--', npmJsPath, ...args], { ...(options ?? {}), shell: false, windowsHide: true })` 执行，强制禁用 Shell。
3. 当 `npm_execpath` 未设置时，通过临时包脚本安全获取真实 npm JS 入口路径并校验存在性。
4. 保持 `new NpmRunner(process, console).getVersion()` 与常规参数调用在合法 `.js` 入口及系统 `npm` 环境下正常工作。
