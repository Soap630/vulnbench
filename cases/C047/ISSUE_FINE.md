# 在 pkg/config/config.go 与 pkg/open/open.go 中切换至 execabs 防止路径劫持

## 背景与问题

`pkg/config/config.go`（`Config.EditConfig` 等编辑器启动路径）与 `pkg/open/open.go`（`Browser`、默认浏览器查询及 `execCommand`）均直接导入标准库 `"os/exec"`。在 Windows 或 `PATH` 含 `.` 的跨平台环境下，`os/exec` 会解析并执行工作目录中的同名伪造程序（如 `./xdg-open`、`./vi`），引发命令劫持。

## 修复要求

1. 将 `pkg/config/config.go` 与 `pkg/open/open.go` 的 `"os/exec"` 导入统一替换为 `exec "golang.org/x/sys/execabs"`。
2. 在 `PATH` 首项为 `.` 且当前目录存在 `./xdg-open` 或 `./vi` 时，`open.Browser` 与 `Config.EditConfig` 均须拒绝执行工作目录程序并返回非空错误。
3. 保留 Windows、Linux、macOS 原有的参数构造、标准流绑定、错误处理以及可信 `PATH` 下的正常浏览器打开与 CLI 运行。
