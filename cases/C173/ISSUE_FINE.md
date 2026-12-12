# 为 Floci VTL 模板引擎启用 Apache Velocity SecureUberspector 与执行预算沙箱以阻断反射 RCE

## 背景与问题

在 `src/main/java/io/github/hectorvent/floci/services/apigateway/VtlTemplateEngine.java` 与 `src/main/resources/org/apache/velocity/runtime/defaults/velocity.properties` 中：
1. Velocity 引擎使用默认的 `org.apache.velocity.util.introspection.UberspectImpl`，未阻断对 `java.lang.Class`、`java.lang.ClassLoader`、`java.lang.Runtime`、`java.lang.ProcessBuilder` 等敏感类型的反射调用，模板表达式如 `#set($rt = $util.class.forName('java.lang.Runtime').getMethod('getRuntime').invoke(null))` 可直接执行任意系统命令。
2. VTL 渲染缺少 `#foreach` 最大迭代数、最大输出字符数（`BoundedWriter`）与执行超时守卫（`VtlExecutionGuard`）。

## 修复要求

1. 将 Velocity 内省器配置为 `org.apache.velocity.util.introspection.SecureUberspector` 并通过 `VtlSandbox` 配置受限类与受限包清单，封禁 `Class`/`ClassLoader`/`Runtime`/`ProcessBuilder`/`System`/`Thread` 等危险反射入口。
2. 在 `VtlTemplateEngine`（及 `AppSyncVtlEngine`）中引入 `VtlSandbox`、`BoundedWriter`、`SandboxedForeach` 与 `VtlExecutionGuard`，强制限制循环迭代、输出长度与执行超时。
3. 保持常规 API Gateway VTL 模板（如 `$input.body`、`$util.escapeJavaScript(...)`、常规 `#foreach` 与变量替换）正常渲染输出。
