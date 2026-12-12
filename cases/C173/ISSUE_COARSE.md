# 阻断 API Gateway VTL 映射模板利用 Java 反射执行任意系统命令

## 问题描述

本地云服务模拟器在渲染 API Gateway 与 AppSync 的 Velocity 模板语言（VTL）映射模板时，直接使用 Apache Velocity 默认的反射内省器（`UberspectImpl`），且未对模板中的循环次数、渲染输出体积与执行耗时施加硬性限制。攻击者构造包含 `$util.class.forName('java.lang.Runtime')` 等反射链的模板，即可直接绕过模板语义在宿主机上执行任意操作系统命令。

## 修复目标

为 VTL 模板引擎切换至安全反射内省策略（`SecureUberspector` 并封禁 `Class`、`ClassLoader`、`Runtime`、`ProcessBuilder` 等高危类与包）并施加循环、输出大小与超时限制，在保证正常 VTL 映射模板渲染完全兼容的前提下彻底阻断反射 RCE。
