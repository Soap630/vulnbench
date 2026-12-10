# 阻止 FileBrowser 越界符号链接访问并加固归档路径与认证体限制

## 背景与问题

FileBrowser 存在三处边界缺陷：`files/file.go` 的 `stat` 与 `http/resource.go` 的 `writeFile` 未校验 `*afero.BasePathFs` 下符号链接经 `filepath.EvalSymlinks` 解析后的真实路径是否仍在用户作用域内，导致越界读取或覆写；`http/raw.go` 的 `getFiles` 在 Linux 上打包时保留文件名中的 `\` 引发跨平台解压穿越；`http/auth.go` 的 `loginHandler` 与 `signupHandler` 未限制请求体大小。

## 修复要求

1. 在 `files/file.go` 中新增 `WithinScope(fsys afero.Fs, p string) (bool, error)`，解析 `*afero.BasePathFs` 根目录与目标（不存在时回溯最近祖先）真实符号链接路径并校验边界；在 `stat` 发现符号链接越界时返回 `os.ErrPermission`。
2. 在 `http/resource.go` 的 `writeFile` 中调用 `files.WithinScope` 拒绝越界写入（返回 `os.ErrPermission`）；在 `http/raw.go` 的 `getFiles` 将 `nameInArchive` 中 `\` 替换为 `/`；在 `http/auth.go` 登录与注册处理器中以 `http.MaxBytesReader` 限制请求体上限为 `1 << 20`。
3. 保持作用域内普通文件与合法域内符号链接经 `NewFileInfo` 正常访问。
