# 在 store/cafs/src/parseTarball.ts 中规范化含反斜杠的归档条目路径

## 背景与问题

在 `store/cafs/src/parseTarball.ts` 中，`parseTarball` 仅在 `fileName.includes('./')` 时调用 `path.posix.join('/', fileName).slice(1)`，未检测 `.\` 且未将 `\` 转为 `/`。恶意 tar 中的 `package/.\sub\..\evil.js` 与 `package/.\shadow.js` 会以原始反斜杠键写入 `files` 映射，造成跨平台路径穿越与文件覆盖风险。

## 修复要求

1. 扩展路径判断条件，同时匹配 `fileName.includes('./')` 与 `fileName.includes('.\\')`。
2. 规范化前先将 `fileName` 中的 `\` 全部替换为 `/`，再通过 `path.posix.join('/', ...).slice(1)` 折叠 `.` 与 `..`，使 `package/.\sub\..\evil.js`、`package/.\shadow.js` 规范为 `evil.js`、`shadow.js`，输出键不含 `.\` 或 `\`。
3. 保留 `package/index.js`、`package/./lib/a.js` 正常解析、后出现同名覆盖及 `offset`、`mode`、`size` 信息。
