# 在网页快捷方式写出流程中校验 URL 协议并转义桌面条目名

## 背景与问题

`yt_dlp/YoutubeDL.py`（`_write_link_file`）与 `yt_dlp/utils/_utils.py`（`iri_to_uri`）在跨平台写出快捷方式时存在两处缺陷：`iri_to_uri` 未限制协议白名单，放行 `file://`、`javascript://` 等危险协议；写出 Linux `.desktop` 文件时未转义名称中的空白、换行和反斜杠，含 `\nExec=...` 的路径可注入执行指令。

## 修复要求

1. 在 `yt_dlp/utils/_utils.py` 中为 `iri_to_uri` 增加仅关键字参数 `allowed_schemes=('http', 'https')`，协议不在白名单时抛出 `ValueError`。
2. 在 `yt_dlp/utils/_utils.py` 新增 `_desktop_entry_localestring`，将 `' '`、`\n`、`\t`、`\r`、`\` 分别转义为 `\s`、`\n`、`\t`、`\r`、`\\`。
3. 在 `yt_dlp/YoutubeDL.py` 的 `_write_link_file` 中，不允许的协议发出警告并跳过写文件；对 `link_type == 'desktop'` 的 `template_vars['filename']` 调用 `_desktop_entry_localestring` 转义防 `Exec=` 注入，同时保留合法 `http`/`https` 快捷方式生成。
