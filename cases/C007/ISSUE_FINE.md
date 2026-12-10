# 在 sdk/pom.xml 中将 aws-crt 依赖升级至 0.12.8 或更高 0.12 维护版本

## 背景与问题

`sdk/pom.xml` 当前声明的 `software.amazon.awssdk.crt:aws-crt` 版本为 `0.12.6`。该版本在 Unix 平台上配置自定义 CA 信任库时，会将自定义根证书追加到默认系统信任库而非替换默认信任库，导致跨平台实际信任范围不一致。`0.12` 维护线自 `0.12.8` 起修复该语义。

## 修复要求

1. 修改 `sdk/pom.xml` 中 `software.amazon.awssdk.crt:aws-crt` 的 `<version>`，升级至 `0.12` 维护线内不低于 `0.12.8` 的固定发行版本（如 `0.12.8`）。
2. 保持该依赖的运行时作用域（默认 `compile` 或 `runtime`）不变。
3. 确保 Maven 离线打包正常产出 SDK JAR，且 `sdk/pom.xml` 与 JAR 内嵌 `pom.xml` 均包含更新后的依赖版本。
