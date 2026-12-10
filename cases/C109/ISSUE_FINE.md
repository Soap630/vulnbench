# 过滤 PostgreSQL 候选路径并改用 execFile 传递独立参数

## 背景与问题

`lib/osinfo.js` 的 Linux PostgreSQL 版本探测逻辑（`versions` 接口）对发现的路径拆分排序后，直接执行 `exec(postgresqlBin[postgresqlBin.length - 1] + ' -V', ...)`。在 JavaScript → 命令解释器边界上，含 shell 元字符的恶意路径（如 `z_postgres;touch ...`）排序后交由 `exec` 会触发命令注入。

## 修复要求

1. 在 `lib/osinfo.js` 处理 PostgreSQL 候选路径时，用 `/^[a-zA-Z0-9/_.-]+$/` 对 `trim()` 后的路径逐项过滤，剔除含特殊字符的无效候选后再排序。
2. 将 `exec(... + ' -V', ...)` 替换为 `execFile(postgresqlBin[postgresqlBin.length - 1], ['-V'], ...)`，以独立参数形式执行而不经 shell 解释。
3. 保留取排序末项并解析版本号的行为，存在恶意候选时仍能从合法路径返回正确版本且无命令执行，无候选或失败时正常完成回调。
