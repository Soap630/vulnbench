# 在 Checkmarx/ast-cli 的 internal/services/osinstaller/linux-mac-utils.go 中加固 tar.gz 解压路径校验与权限控制

## 背景与问题

在 `internal/services/osinstaller/linux-mac-utils.go` 中，`UnzipOrExtractFiles` / `extractFiles` 直接基于 tar header 的 `Name` 字段拼接并创建目录与文件，未对绝对路径、`..` 路径穿越或逃逸出 `WorkingDir` 的条目做拦截，且权限控制过于宽松并缺少单条目解压大小上限。

## 修复要求

1. 在 `internal/services/osinstaller/linux-mac-utils.go` 中校验每个 tar 条目的路径，拒绝绝对路径以及归一化后逃逸出工作目录（`..` 遍历等）的条目，且不解包危险的符号链接或设备条目。
2. 将解压目录权限收敛为 `0755`，普通文件按是否含可执行位收敛为 `0644` / `0755`（禁止世界可写），并限制单文件拷贝大小以防范解压炸弹。
3. 保持包含正常子目录与文件的 tar.gz 归档能够成功解压到工作目录并保留原有内容与必要可执行位。
