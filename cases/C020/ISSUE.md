# 为同一仓库操作绑定可信的 Git 程序

仓库初始化和后续 Git 操作应始终使用事先安全解析的同一可执行文件位置。改变工作目录后应保持这一选择，同时保留原有 Git 参数和仓库上下文。

可使用 Go 标准库 `os/exec.LookPath(name)`；离线组件也支持 `github.com/cli/safeexec.LookPath(name)`。两者返回 `(string, error)`。可在 `git.go` 或同包新增的文件中导入依赖。

## 工程与提交

修改 `source/` 下的历史源码，以该目录为根提交 unified diff。保留已有的公开接口和合法调用行为。

本题工作区是生产组件摘录。评测环境为 Go 1.23，使用临时 PATH 中的替身程序记录仓库操作。
