# 在 Conductor 的 ScriptEvaluator.java 与 PythonEvaluator.java 中加固 GraalVM 宿主访问控制

## 背景与问题

1. `core/src/main/java/com/netflix/conductor/core/events/ScriptEvaluator.java` 的 `createNewContext()` 直接使用 `.allowHostAccess(HostAccess.ALL)`，使脚本可以通过 `$.getClass()` 反射获取 `java.lang.Class`、`java.lang.reflect.Method`、`java.lang.Runtime` 和 `java.lang.ProcessBuilder` 并执行任意系统命令。
2. `core/src/main/java/com/netflix/conductor/core/execution/evaluators/PythonEvaluator.java` 在创建 Polyglot 上下文时调用了 `.allowAllAccess(true)`，未关闭默认宿主权限。

## 修复要求

1. 在 `ScriptEvaluator.java` 的 `createNewContext()` 中基于 `HostAccess.newBuilder(HostAccess.ALL)` 显式拒绝访问 `Class`、`ClassLoader`、`java.lang.reflect.Method`、`Field`、`Constructor`、`Array`、`Runtime`、`ProcessBuilder`、`Process`、`System`、`Thread` 与 `ThreadGroup`，并将该受限 `HostAccess` 应用到 GraalJS 上下文。
2. 在 `PythonEvaluator.java` 中移除 `.allowAllAccess(true)`，改用默认最小权限的 `Context.newBuilder("python").build()`。
3. 保持 `ScriptEvaluator.eval` / `evalBool` 对常规算术、字符串处理以及对输入 `Map` 数据的正常求值无回归。
