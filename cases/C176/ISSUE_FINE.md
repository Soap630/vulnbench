# 在 app-builder 的 zipx 解压器与 pkg/fs 文件创建流程中增加符号链接越界校验与 O_NOFOLLOW

## 背景与问题

1. 在 `pkg/archive/zipx/unzip.go` 中，`Extractor.createSymlink` 直接调用 `os.Symlink(string(buffer), filePath)`，未对绝对路径或含 `..` 的相对符号链接目标进行输出目录边界校验。
2. 在 `pkg/fs/file.go` 中，`createFileAndCreateParentDirIfNeeded` 使用 `os.O_WRONLY|os.O_CREATE|os.O_TRUNC` 打开文件，在 Unix 平台上会静默跟随目的地已存在的符号链接，使恶意归档可通过两阶段条目（先建外指链接、再写同名文件）实现任意文件覆写。

## 修复要求

1. 在 `pkg/archive/zipx/unzip.go` 中为 `Extractor` 增加 `isLinkTargetInsideOutputDir(linkPath, linkTarget)` 边界检查，将输出目录与解析后的链接目标均转换为绝对规范路径后比对前缀，拒绝逃逸出 `outputDir` 的符号链接并返回错误。
2. 新增平台条件编译文件 `pkg/fs/openflag_unix.go`（`openNoFollowFlag = syscall.O_NOFOLLOW`）与 `pkg/fs/openflag_windows.go`（`openNoFollowFlag = 0`），并在 `pkg/fs/file.go` 的 `createFileAndCreateParentDirIfNeeded` 中附加 `openNoFollowFlag`。
3. 保持普通 ZIP 文件及指向输出目录内部的合法相对符号链接正常解压。
