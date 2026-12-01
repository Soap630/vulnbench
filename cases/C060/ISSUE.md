# 从组件包下架已停止支持的两个代理

从历史组件包下架 CSV Agent 与 Airtable Agent 的注册入口，并移除未再使用的 Pyodide 常规依赖和 pythonCodeValidator 导出。保留 Tool Agent 的注册标识、展示名、现有包依赖以及相邻公共导出。

检查发布用包清单、公共导出和三个生产节点的注册元数据。适配器只加载元数据，不解释 CSV 或运行节点。修改 `source/` 中的生产组件，以该目录为根提交 unified diff。
