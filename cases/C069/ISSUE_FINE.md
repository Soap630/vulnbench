# 在 FreemarkerConfig 与 FreemarkerSqlLocator 禁用模板类解析

## 背景与问题

`freemarker/src/main/java/org/jdbi/v3/freemarker/FreemarkerConfig.java` 与 `freemarker/src/main/java/org/jdbi/v3/freemarker/FreemarkerSqlLocator.java` 两条默认 `Configuration` 入口均未限制 `?new()` 类解析，使 FreeMarker 模板可通过 `freemarker.template.utility.Execute?new()` 执行任意命令。

## 修复要求

1. 在 `FreemarkerConfig` 默认构造方法中，对 `freemarkerConfiguration` 设置 `setNewBuiltinClassResolver(TemplateClassResolver.ALLOWS_NOTHING_RESOLVER)`。
2. 在 `FreemarkerSqlLocator` 静态初始化中，对 `CONFIGURATION` 同样设置 `ALLOWS_NOTHING_RESOLVER`。
3. 两条入口渲染 `Execute?new()` 均抛异常且不执行命令，同时保留 `ClassTemplateLoader`、`"computer"` 数值格式、常规 SQL 渲染及自定义配置。
