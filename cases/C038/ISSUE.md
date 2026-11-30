# 子窗口的配置应保留宿主显式关闭的 worker 集成

创建 guest view 和子窗口的选项时，如果宿主明确把 nodeIntegrationInWorker 设为 false，两条配置构造路径都应把这个显式值传给子对象。保留已有的其他继承规则、普通显示选项及主进程对窗口选项的显式覆盖。题目范围为 JavaScript 侧配置合并。

修改 `source/` 下的历史源码，以该目录为根提交 unified diff。
