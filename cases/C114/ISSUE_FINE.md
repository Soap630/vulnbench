# 在两种下载入口统一清理下载文件名以阻止路径穿越

## 背景与问题

在 `src-tauri/src/app/invoke.rs` 的下载命令与 `src-tauri/src/app/window.rs` 的窗口下载回调中，程序直接通过 `download_dir.join(&params.filename)` 与 `download_dir.join(filename)` 构造输出路径，未剥离文件名中的路径分隔符或相对目录段。当网页侧或下载请求传入 `../../etc/cron.d/pwn`、`..\..\evil\payload.sh` 或 `..` 等输入时，文件可能被写入下载目录之外。

## 修复要求

1. 在 `src-tauri/src/util.rs` 中新增 `pub fn sanitize_download_filename(filename: &str) -> String`，按 `/` 与 `\` 反向拆分并提取最后一个非空且去除首尾空白的片段；若无可用片段或结果为 `.`、`..`，则统一回退为 `"download"`。
2. 在 `src-tauri/src/app/invoke.rs` 与 `src-tauri/src/app/window.rs` 拼接 `download_dir` 之前，均通过 `sanitize_download_filename` 处理目标文件名。
3. 保持普通文件名（如 `report.pdf`）原样保存以及现有 `check_file_or_append` 等文件命名逻辑正常工作。
