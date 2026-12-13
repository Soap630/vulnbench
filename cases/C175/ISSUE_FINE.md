# 修复 node-tar 的 normalizeUnicode 与 PathReservations 对 Unicode 折叠等价路径未串行化的问题

## 背景与问题

在 `src/normalize-unicode.ts` 与 `src/path-reservations.ts` 中：
1. `normalizeUnicode(s)` 仅返回 `s.normalize('NFD')`。
2. `PathReservations.reserve` 在非 `win32` 平台调用 `stripTrailingSlashes(join(normalizeUnicode(p))).toLowerCase()` 生成预约键。
3. 对于德语 `ß` 与 `ss` 等字符，`'ß'.normalize('NFD').toLowerCase()` 仍为 `'ß'`，而经过大小写折叠往返（如 `.toLocaleLowerCase('en').toLocaleUpperCase('en')`）后会统一折叠为 `'SS'`。由于二者未映射到相同键，`PathReservations` 允许 `['ß']` 与 `['ss']` 同时运行，破坏并行解包时的路径互斥保护。

## 修复要求

1. 在 `src/normalize-unicode.ts` 的 `normalizeUnicode` 中将缓存值更新为 `s.normalize('NFD').toLocaleLowerCase('en').toLocaleUpperCase('en')`，以统一折叠等价字符与重音符号。
2. 在 `src/path-reservations.ts` 中移除多余的 `.toLowerCase()` 调用，直接使用 `stripTrailingSlashes(join(normalizeUnicode(p)))` 作为预约键。
3. 保证不同路径仍可并发预约执行、相同路径与 Unicode 折叠等价路径（如 `ß` 与 `ss`）均严格按顺序串行执行。
