# 在拼接 Stata ado 包安装命令前校验包名与源地址以防止跨语言命令注入

## 背景与问题

在 `mcp-for-stata` 的 Python MCP 与 Stata 解释器边界中，`src/stata_mcp/api/ado_install.py`（`ado_package_install`）及 `src/stata_mcp/stata/builtin_tools/ado_install/` 下 `ssc_install.py`（`SSC_Install`）、`net_install.py`（`NET_Install`）、`github_install.py`（`GITHUB_Install`）直接拼接 `package` 与 `directory_or_url` 送入 `controller.run`，未拦截换行、分号、引号或 `!`，造成命令注入。

## 修复要求

1. 在 `src/stata_mcp/guard/input_validation.py`（由 `guard/__init__.py` 导出）实现 `validate_ado_package_name`、`validate_net_source_location`、`validate_install_source`、`validate_stata_identifier`：限定源为 `ssc`/`net`/`github`，校验 Stata 标识符、安全 `owner/repo` 及无危险字符的 `net` 源地址，同步复用于 `stata_help.py` 与 `mcp_servers.py`。
2. 上述安装类 `install` 与 `ado_package_install` 在 `controller.run` 前强制校验，非法输入抛 `ValueError` 且不下发命令，合法输入正常生成命令。
