# 在 GroovySandbox.java 新增基础安全编译配置拦截 AST 转换

## 背景与问题

`src/main/java/org/jenkinsci/plugins/scriptsecurity/sandbox/groovy/GroovySandbox.java` 的 `createSecureCompilerConfiguration()` 仅添加 `SandboxTransformer`，未拦截编译期 AST 转换也未禁用 `GrabAnnotationTransformation`，使 `@ASTTest` 等在解析阶段绕过 Groovy 沙箱。

## 修复要求

1. 新增静态无参工厂 `createBaseCompilerConfiguration()`，每次返回独立的 `CompilerConfiguration`。
2. 在基础配置中注册 `RejectASTTransformsCustomizer`，并通过 `setDisabledGlobalASTTransformations` 禁用 `groovy.grape.GrabAnnotationTransformation`。
3. 让 `createSecureCompilerConfiguration()` 基于 `createBaseCompilerConfiguration()` 再添加 `SandboxTransformer`，拒绝 `@ASTTest` 编译期执行且保留正常 Groovy 求值。
