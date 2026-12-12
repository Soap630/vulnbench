# 在 OpenAM Groovy 沙箱值过滤器中前置拦截进程执行扩展方法

## 背景与问题

在 `openam-scripting/src/main/java/org/forgerock/openam/scripting/sandbox/GroovySandboxValueFilter.java` 中，`onMethodCall(Invoker invoker, Object receiver, String method, Object... args)` 委托父类放行对白名单接收者（如 `String`/`GString`、`List`、`String[]`）的方法调用，直到调用完成后才过滤返回值 `Process`。因此攻击者可在沙箱内执行：
- `"cmd".execute()` / `"cmd".execute(env, dir)`（`CharSequence` 接收者）；
- `["sh", "-c", "..."].execute()`（`List` 接收者）；
- `(["sh", "-c", "..."] as String[]).execute()`（`String[]` 接收者）；
- `"cmd".invokeMethod("execute", null)`（经 `GroovyObject#invokeMethod` 绕过方法名直检）。

## 修复要求

1. 在 `GroovySandboxValueFilter.onMethodCall` 入口处（位于 `isClosureCall` / `super.onMethodCall` 之前）增加前置检查。
2. 识别直接调用 `execute` 以及通过 `invokeMethod` 且首个参数为 `"execute"` 的调用；当接收者为 `CharSequence`、`java.util.List` 或 `String[]` 时立即抛出 `SecurityException`。
3. 保持非 `execute` 方法、其他非进程接收者上的同名业务方法以及普通白名单脚本和闭包调用不受影响。
