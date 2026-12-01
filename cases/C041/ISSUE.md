# 将 Windows 锁文件的创建模式传给本机接口

在 Windows 创建锁文件时，将调用方的模式传给创建接口。仅所有者有权限的模式需要受保护的访问控制表，为所有者、系统及管理员保留完全控制。带组或其他用户权限的模式沿用父目录权限。保留只读属性及有效描述符的返回行为。

切片所在模块提供 `_nt_create(path, access, attributes, share, disposition, *, descriptor=None) -> (handle, status)`。权限描述符使用 `ctypes.c_void_p`，可由 `_advapi32.ConvertStringSecurityDescriptorToSecurityDescriptorW(sddl, revision, output, length)` 转换；该函数通过输出指针返回描述符，非零表示成功。模块也提供 `ctypes` 和 `functools.cache` 导入的 `cache`。

修改 `source/` 下的历史生产组件，以该目录为根提交 unified diff。

本题验证范围为运行锁文件创建参数的生产代码，由内存后端记录传给创建接口的权限描述符和属性。
