# 按 BSD 系统路径读取主机标识

BSD 主机探测器应先读 /etc/hostid，读取失败后使用 /bin/kenv 查询 smbios.system.uuid。保留参数顺序和标识的空白清理，两种读取均失败时报告实际尝试的位置。

运行 BSD 生产读取方法，文件读取和系统工具调用由内存记录器提供。 修改 `source/` 中的生产文件并提交 unified diff。历史许可见 `licenses/`。
