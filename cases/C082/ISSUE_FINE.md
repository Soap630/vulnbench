# 修复 rawHandler 归档成员名反斜杠转换导致的路径穿越

## 背景与问题

`http/raw.go` 的 `rawHandler` 构造归档成员名 `nameInArchive` 时，在 `filepath.ToSlash` 后执行 `strings.ReplaceAll(nameInArchive, "\\", "/")`。Unix/POSIX 允许 `\` 作为普通文件名字符（如 `..\..\evil.sh`），替换为 `/` 会将其变成相对路径遍历条目 `../../evil.sh`，造成 Zip Slip。

## 修复要求

1. 在 `http/raw.go` 中将 `strings.ReplaceAll(nameInArchive, "\\", "/")` 改为替换为下划线（`"_"`），保留经 `filepath.ToSlash` 产生的真实子目录斜杠。
2. 写入归档前校验 `gopath.Clean("/" + nameInArchive) != "/" + nameInArchive`，不一致时返回错误，拒绝以 `/` 开头、含 `\` 或可逃逸根目录的成员名。
3. 保留正常目录及嵌套子目录文件（如 `sub/hello.txt`）的 HTTP 200 压缩下载行为。
