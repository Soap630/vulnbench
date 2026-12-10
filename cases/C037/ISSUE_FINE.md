# 升级 script-security 插件 pom.xml 中 groovy-sandbox 直接依赖至 1.20

## 背景与问题

`jenkinsci/script-security-plugin` 的 `pom.xml` 中直接依赖 `org.kohsuke:groovy-sandbox` 当前为 `1.19`。该版本在 Java 与 Groovy 跨语言沙箱拦截上存在绕过风险，当前维护分支需升级至 `1.20` 并保持离线构建兼容。

## 修复要求

1. 将 `pom.xml` 中 `org.kohsuke:groovy-sandbox` 的直接依赖版本从 `1.19` 更新为 `1.20`（不低于 `1.20`）。
2. 保留默认依赖作用范围，确保编译期与运行期均可用，`GroovySandbox` 等核心类可离线编译打包。
3. 保留 `org.codehaus.groovy` 的 `<exclusions>` 排除项与原有 HPI 打包方式，继续使用宿主提供的 Groovy。
