# 按启动配置选择应用清单

启动查找使用 appSearchPaths 的顺序。启用 appSearchPathsOnlyLoadASAR 时先通过启动器提供的 _getOrCreateArchive 确认候选归档，再读取其清单。保留普通查找模式、首个可用清单及加载错误后的继续查找，用过的临时助手应从进程对象移除。

内存候选目录上的启动清单选择和助手生命周期，止于清单读取。修改 `source/` 中的生产组件，以该目录为根提交 unified diff。
