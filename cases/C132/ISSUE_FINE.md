# 加固字幕 ZIP 解压大小上限与 IPC 字幕路径边界校验

## 背景与问题

在 `src/ipc/subtitles.js` 中，`extractFirstSubtitleFromZip` 未限制存储条目与 `zlib.inflateRawSync` 的解压输出大小，也未先对条目名做 `path.basename` 清理，易受 ZIP 炸弹与目录名污染；`get-subtitle-url` 临时文件缺少定时清理；`download-subtitles-for-file` 未校验 `filePath` 为已知下载目录中的现有常规文件。

## 修复要求

1. 定义 10 MiB 上限（`10 * 1024 * 1024`）与扩展名白名单 `SUBTITLE_EXTS`（`srt`/`vtt`/`ass`/`ssa`）；在 `extractFirstSubtitleFromZip` 中先清理 `path.basename` 并校验扩展名，对未压缩条目（`0`）与 DEFLATE 条目（`8`，传入 `maxOutputLength`）限制大小，超限时跳过使 `get-subtitle-url` 返回 `{ ok: false, ... }`。
2. 为 `get-subtitle-url` 临时文件设置定时清理；在 `download-subtitles-for-file` 中校验 `path.resolve(filePath)` 为现有常规文件且位于 `getDownloads()` 已知文件或 `downloadPath` 内，并用 `SUBTITLE_EXTS` 校验扩展名。
3. 保持正常 DEFLATE 字幕 ZIP 提取与合法下载目录字幕写入正常。
