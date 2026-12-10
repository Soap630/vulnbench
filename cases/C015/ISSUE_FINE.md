# 将 desktop、url、webloc 移出默认扩展名白名单并仅对显式快捷方式导出放行

## 背景与问题

`yt_dlp/utils/_utils.py` 中 `_UnsafeExtensionError.ALLOWED_EXTENSIONS` 默认允许 `'desktop'`、`'url'` 与 `'webloc'`，使普通媒体输出的 `replace_extension()` 和 `_UnsafeExtensionError.sanitize_extension()` 也会放行具有操作系统启动语义的快捷方式扩展名。

## 修复要求

1. 在 `yt_dlp/utils/_utils.py` 中从 `_UnsafeExtensionError.ALLOWED_EXTENSIONS` 移除 `'desktop'`、`'url'`、`'webloc'`，确保普通调用 `replace_extension()` / `sanitize_extension()` 传入这三类扩展名时抛出 `_UnsafeExtensionError`。
2. 为 `_UnsafeExtensionError.sanitize_extension()` 与 `_change_extension()` 增加仅关键字参数 `_allowed_exts=()`，当提供该参数时优先使用其作为允许集合。
3. 在 `yt_dlp/YoutubeDL.py` 写入显式请求的互联网快捷方式调用 `replace_extension()` 时传入 `_allowed_exts=tuple(LINK_TEMPLATES)`，确保显式快捷方式导出（如 `writedesktoplink`）与正常媒体扩展名（如 `mp4`、`mkv`）继续可用。
