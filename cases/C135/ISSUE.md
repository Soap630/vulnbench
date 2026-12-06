# 阻断 Groovy 沙箱中绕过白名单检查的构造器调用

## 背景与问题

Jenkins Script Security Plugin 通过 `GroovyCallSiteSelector` 与 `StaticWhitelist` 拦截 Groovy 沙箱内的方法与构造器调用。当脚本利用构造器调用分派或 `GroovyInterceptable` 边界时，未完整匹配的构造器可能绕过白名单校验直接实例化危险类，导致沙箱逃逸。

## 修复要求

1. 在 `GroovyCallSiteSelector.java` 中正确处理构造器选择与 `GroovyInterceptable` 检查，确保无法通过构造器分派绕过沙箱。
2. 同步完善 `StaticWhitelist.java` 与默认 `blacklist` 规则，保持合法白名单方法与常规 Groovy 表达式正常执行。
