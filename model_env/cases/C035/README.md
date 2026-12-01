# C035 组件开发

在题目根目录执行 `dev/build cygwin` 和 `dev/run cygwin scratch/Try.rs`。将平台参数换成 `linux` 可运行 Unix 分支。示例调用生产函数并输出目录组件数量和首选分隔符。

入口使用组件的 mod.rs 选择后端，将 target_os 映射到编译参数 fixture_os。路径前缀解析和系统调用不在摘录内。
