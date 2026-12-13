# 在 mcp-for-stata 的 StataDo.execute_dofile 中校验 log_file_name 防止 Stata 命令注入

## 背景与问题

在 `src/stata_mcp/stata/stata_do/do.py` 中：
1. `StataDo.execute_dofile` 接收可选参数 `log_file_name`，在未做格式校验的情况下直接用于生成 `log_file` 路径，并传入 `_execute_unix_like` / `generate_log_command` 拼接为 `log using "{log_file.as_posix()}", ...`。
2. 攻击者传入如 `foo", replace
!touch /tmp/pwn
//` 或 `../../escape` 的 `log_file_name`，即可向生成的临时 `.do` 文件注入任意 Stata/Shell 命令或写出日志目录之外。

## 修复要求

1. 在 `src/stata_mcp/stata/stata_do/do.py` 中定义白名单正则 `LOG_FILE_NAME_PATTERN = re.compile(r"^[A-Za-z0-9_.-]{1,128}$")` 与静态校验方法 `StataDo._validate_log_name(log_name)`，拒绝不匹配白名单字符集或路径分段包含 `""`、`.`、`..` 的输入并抛出 `ValueError`。
2. 在 `StataDo.execute_dofile` 中对确定的 `log_name` 先执行 `self._validate_log_name(log_name)` 再通过 `self.generate_log_file(log_name)` 生成路径。
3. 保持合法 `log_file_name`（及默认时间戳日志名）在 Unix 环境下正常执行并返回日志路径字典。
