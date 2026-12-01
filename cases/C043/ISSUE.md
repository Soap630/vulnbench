# 按目录属性选择 Windows 锁数据库的位置

Windows 读写锁在私有目录中可直接连接数据库。在共享目录中，使用绑定到同一文件身份的私有目录链接，将链接交由成功建立的连接持有，失败时释放。每次连接均需保留调用参数并关闭准备阶段的描述符。

模块提供 `_directory_is_private(directory: str) -> bool`、`_identity_of_fd(fd) -> (device, inode)` 及 `_link_beside_on_windows(database, identity)`。后者返回带 `.database` 路径的链接对象。`_remove_link_directory(link)` 释放链接，连接对象的 `retain_link(link)` 接收其所有权，也接受 `None`。模块可使用 `pathlib.Path` 与 `os.fspath`。

修改 `source/` 下的历史生产组件，以该目录为根提交 unified diff。

本题验证范围为运行生产连接选择函数，使用内存数据库接口记录私有目录选择、连接参数及清理。
