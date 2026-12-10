# 安全保留并转义虚拟环境控制台脚本中的解释器路径

## 背景与问题

当 `virtualenv` 在含空格或 Shell 元字符（如 `$(touch ...)`）的目录中安装种子包时，`src/virtualenv/seed/embed/via_app_data/pip_install/base.py` 生成的 POSIX 控制台脚本未对 `/bin/sh` 包装头中的解释器路径做 Shell 引号转义，执行脚本会触发命令替换；`src/virtualenv/seed/embed/pip_invoke.py` 安装生成的启动脚本同样存在该问题。

## 修复要求

1. 在 `src/virtualenv/seed/embed/via_app_data/pip_install/base.py` 新增并导出 `shell_shebang(executable: str, post_interp: bytes = b"") -> bytes`，结合 `shlex.quote` 与反斜杠转义构造安全的 `#!/bin/sh` 包装头；在脚本生成器中覆写 `_build_shebang`，POSIX 多词 shebang 改用 `shell_shebang`。
2. 在 `src/virtualenv/seed/embed/pip_invoke.py` 的 `run` 中于 POSIX 下调用 `_rewrite_launchers(creator)`，用 `shell_shebang` 重写受影响脚本启动头，保留权限并同步更新 `RECORD` 哈希与长度。
3. 确保普通路径及含 `$(...)` 路径的 `bin/pip --version` 正常执行且不触发命令替换。
