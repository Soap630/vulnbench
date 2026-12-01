# 使用适合平台的读取接口获取软锁标记

读取普通软锁标记时，Windows 分支需使用不会等待机会锁的读取接口；Unix 分支沿用只读打开方式。保留标记内容、大小上限和元数据，在完成读取或出现读取错误时关闭描述符。

模块提供 `open_read_without_oplock_wait(path: str) -> int`，用于在 Windows 打开标记并返回可交给 `os.read`、`os.fstat` 和 `os.close` 的描述符。平台标识为 `sys.platform`。

修改 `source/` 下的历史生产组件，以该目录为根提交 unified diff。

本题验证范围为运行历史标记读取函数，用内存描述符记录打开方式、读取上限和关闭行为。
