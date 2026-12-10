# 在读取进程统计信息前将 PID 严格转换为十进制整数

## 背景与问题

在 `lib/stats.js` 中，`stats.proc_calc` 通过 `p.join('/proc', ''+pid, 'stat')` 读取 Linux 进程状态，`stats.ps` 直接将 `pid` 拼接至 `ps -o pcpu,rss -p ` 命令字符串，`stats.win` 则将其拼入 Windows 查询参数。由于三处入口均未先对 `pid` 进行整数转换，调用方传入相对路径穿越字符串（如从 `/proc` 跳出的相对路径）、`'self'` 或含 Shell 元字符的字符串时，会读取 `/proc` 之外的文件或触发命令注入。

## 修复要求

1. 在 `lib/stats.js` 的 `proc_calc`、`ps` 与 `win` 方法入口处，统一使用 `pid = parseInt(pid, 10)` 将传入 PID 严格转换为十进制整数，防止路径穿越字符串或 `'self'` 等非数字标识被拼入 `/proc` 路径或外部命令。
2. 对非法或非数字 PID 通过回调返回错误（`err` 非空且无有效统计结果），同时保持 `pidusage.stat` 对合法数字及纯数字字符串（如当前 `process.pid`）的 CPU 与内存查询正常返回。
