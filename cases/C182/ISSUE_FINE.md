# 禁止 ArcadeDB ScriptTriggerExecutor 访问 java.lang.* 并关闭 GraalPolyglotEngine 的 IOAccess 与 PolyglotAccess

## 背景与问题

1. 在 `engine/src/main/java/com/arcadedb/schema/trigger/ScriptTriggerExecutor.java` 中，构建 `GraalPolyglotEngine` 时配置了 `.setAllowedPackages(Arrays.asList("java.lang.*", "java.util.*", "java.time.*", "java.math.*"))`。放行 `java.lang.*` 使触发器脚本可通过 `Java.type("java.lang.Runtime").getRuntime().exec(...)` 或 `ProcessBuilder` 绕过 `allowCreateProcess(false)` 执行任意操作系统命令。
2. 在 `engine/src/main/java/com/arcadedb/query/polyglot/GraalPolyglotEngine.java` 中，`Context.Builder` 配置了 `allowIO(IOAccess.ALL)` 与 `allowPolyglotAccess(PolyglotAccess.ALL)`，允许脚本通过 `load(path|url)` 读取宿主文件或切换到其他多语言引擎逃逸沙箱。

## 修复要求

1. 在 `ScriptTriggerExecutor.java` 中将 `setAllowedPackages` 缩减为 `Arrays.asList("java.util.*", "java.time.*", "java.math.*")`，禁止宿主类查找 `java.lang.*`。
2. 在 `GraalPolyglotEngine.java` 中将 `allowIO(IOAccess.ALL)` 改为 `allowIO(IOAccess.NONE)`，将 `allowPolyglotAccess(PolyglotAccess.ALL)` 改为 `allowPolyglotAccess(PolyglotAccess.NONE)`。
3. 保证常规 JavaScript 触发器（读写 `record`、返回布尔值控制中止、使用 JS 原生对象及 `java.util.*`/`java.time.*`/`java.math.*`）正常运行。
