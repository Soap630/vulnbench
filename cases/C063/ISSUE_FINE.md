# 在 ScriptContent.java 按审批状态选用沙箱引擎并隔离缓存

## 背景与问题

`src/main/java/hudson/plugins/emailext/plugins/content/ScriptContent.java` 始终使用无限制 `groovy.text.SimpleTemplateEngine(shell)`，且仅以 `text` 作 `templateCache` 键。未审批模板（`!approvedScript`）可在编译阶段借 `@ASTTest` 绕过沙箱，且不同审批状态混用缓存。

## 修复要求

1. `!approvedScript` 时选用 `new hudson.plugins.emailext.groovy.sandbox.SimpleTemplateEngine(shell, true)`；已审批时保留 `groovy.text.SimpleTemplateEngine(shell)`。
2. 确保该受限引擎 `(GroovyShell, boolean)` 随插件打包，配合安全编译配置可正常渲染并阻断 `@ASTTest` 编译期执行。
3. 将 `templateCache` 键改为 `text + ":" + approvedScript`，实现同状态复用、跨状态隔离，保留 `SoftReference<Template>` 回收重建。
