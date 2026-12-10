# 阻断 Groovy 沙箱中绕过白名单检查的构造器与拦截调用

## 背景与问题

在 `script-security-plugin` 的 JVM/Groovy 沙箱边界中，`src/main/java/org/jenkinsci/plugins/scriptsecurity/sandbox/groovy/GroovyCallSiteSelector.java` 未将 `GroovyInterceptable` 调用路由至 `invokeMethod`；且 `src/main/java/org/jenkinsci/plugins/scriptsecurity/sandbox/whitelists/StaticWhitelist.java` 与 `src/main/resources/org/jenkinsci/plugins/scriptsecurity/sandbox/whitelists/blacklist` 未永久封禁内部构造器包装类，导致沙箱绕过。

## 修复要求

1. `GroovyCallSiteSelector.types` 返回 `Set<Class<?>>`；`method` 遇到实现 `GroovyInterceptable` 且非 `invokeMethod` 的调用时改路由至 `invokeMethod(method, args)`。
2. 将 `Checker$SuperConstructorWrapper` 与 `Checker$ThisConstructorWrapper`（`org.kohsuke.groovy.sandbox.impl`、`java.lang.Object[]`）加入 `PERMANENTLY_BLACKLISTED_CONSTRUCTORS` 与 `blacklist`，使 `isPermanentlyBlacklistedConstructor` 返回 `true`，并保持常规方法与构造器校验正常。
