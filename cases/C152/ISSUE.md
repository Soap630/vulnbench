# 题目 C152：在拼接 Stata ado 包安装命令前校验包名与源地址以防止跨语言命令注入

## 背景与问题描述

`mcp-for-stata` 通过 Python MCP 工具桥接本地 Stata 命令行解释器，其中 `ado_package_install` 以及底层 `SSC_Install`、`NET_Install`、`GITHUB_Install`（位于 `src/stata_mcp/stata/builtin_tools/ado_install/`）直接将用户提供的 `package` 包名和 `directory_or_url` / `package_source_from` 源路径插值拼接到 Stata 命令字符串中（如 `f"ssc install {package}, replace"`、`f"net install {package}, from({directory_or_url})"`、`f"github install {package}, replace"`），再送入 `self.controller.run(install_command)` 执行。

由于未对 `package`、`source` 与 `directory_or_url` 做任何格式校验，攻击者可传入包含换行符、分号、空格、引号或 `!`（Stata 外部 shell 执行指令）的恶意字符串（例如 `"reghdfe\n!id"` 或 `"owner/repo; !whoami"`），在 Stata 解释器中注入任意 Stata 或操作系统命令（CVE-2026-55071）。

## 修复要求

1. 集中实现并接入针对 Stata 命令参数的严格白名单校验（如 `validate_ado_package_name`、`validate_net_source_location`、`validate_install_source`）：
   - `ssc` 与 `net` 包名仅允许合法的 Stata 标识符（不含空白、换行、分号、引号、`!`、`$` 等危险字符）；
   - `github` 包名仅允许合法的 `owner/repo` 仓库标识；
   - `net` 安装源地址拒绝包含空白、换行、引号、括号、分号、`!` 等可能跳出 `from(...)` 语法的字符。
2. 在 `SSC_Install.install`、`NET_Install.install`、`GITHUB_Install.install` 以及上层 `ado_package_install` 入口在构造命令并调用 `controller.run(...)` 之前强制执行校验，非法输入立即抛出 `ValueError` 且不得下发命令。
3. 合法包名（如 `reghdfe`、`SepineTam/TexIV`）和合法源地址（如 `https://example.com/stata`）仍可正常生成并下发对应 Stata 安装命令。
