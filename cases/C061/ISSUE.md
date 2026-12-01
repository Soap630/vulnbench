# 在创建子窗口时传递继承的窗口首选项

为 openGuestWindow 增加可选 inheritedSandboxFlags。在调用自定义窗口工厂前，将非零标志作为 openerSandboxFlags 传给子窗口，同时保留其他 webPreferences、尺寸和显示配置。缺省或零值沿用原有首选项。

调用历史窗口选项构造逻辑，使用内存工厂观察普通数值标志和已有选项。修改 `source/` 中的生产组件，以该目录为根提交 unified diff。
