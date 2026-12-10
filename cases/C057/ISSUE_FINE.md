# 在 FilterScript.java 延迟沙箱求值并升级 pom.xml 依赖

## 背景与问题

`src/main/java/hudson/matrix/FilterScript.java` 的 `parse(String)` 提前调用 `shell.parse(expression)` 缓存 `Script`，使 `@ASTTest` 等注解在沙箱外执行；且 `pom.xml` 的 `script-security`（`1.13`）与 `jenkins.version`（`1.609`）过旧，不支持接收源码文本的新沙箱接口。

## 修复要求

1. 将 `FilterScript` 的 `script` 字段与构造器参数改为 `String`；`parse` 对空白返回 `defaultScript`，非空仅保存原文不编译。
2. 在 `evaluate(Binding context)` 用 `createSecureClassLoader`、`context` 与 `createSecureCompilerConfiguration` 创建 `GroovyShell`，交 `GroovySandbox.run(shell, script, Whitelist.all())` 求值，保留 `RejectedAccessException` 拒绝回调。
3. 更新 `pom.xml`：`script-security` 升至 `1.54`，`jenkins.version` 升至 `2.7.3`（`>= 2.7.3`），`java.level` 设为 `7`。
