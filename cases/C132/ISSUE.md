# 加固字幕 ZIP 解压大小上限与 IPC 字幕路径校验

## 背景与问题

在 `src/ipc/subtitles.js` 的 ZIP 解压与字幕 IPC 处理器中，存在两类残留安全风险：
1. `extractFirstSubtitleFromZip` 未限制解压后的字节上限（存储或 DEFLATE 压缩条目），也未在提取阶段即清理 `path.basename`，易受 ZIP 炸弹与目录名污染影响。
2. 字幕读写/清理 IPC 处理未对外部路径施加严格的允许目录与扩展名约束。

## 修复要求

1. 在 `extractFirstSubtitleFromZip` 中对存储和压缩条目的解压输出施加合理上限（如 10 MiB），并对条目名执行 `path.basename` 清理与白名单扩展名检查。
2. 加固字幕 IPC 文件路径边界校验，阻止访问受控目录外的任意文件，同时保持常规字幕解压与读取正常。
