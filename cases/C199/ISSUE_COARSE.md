# 修复工作流引擎嵌入式脚本评估器允许反射调用宿主类执行命令的沙箱逃逸漏洞

## 问题描述

分布式工作流编排引擎通过多语言脚本评估器（基于 GraalVM Polyglot 运行 JavaScript 与 Python）对工作流任务中的动态表达式和内联脚本求值。当前实现向 JavaScript 上下文授予了不受限制的全部宿主访问权限（`HostAccess.ALL`），并向 Python 上下文授予了全权访问（`allowAllAccess(true)`）。攻击者可在工作流表达式中利用传入的 Java 对象通过反射链路（如获取 `Class`、`ClassLoader`、`Method`、`Runtime`、`ProcessBuilder` 等核心宿主类）直接在服务端执行任意操作系统命令。

## 修复目标

收紧嵌入式脚本评估器的多语言沙箱宿主访问边界：禁止 JavaScript 评估器访问危险的反射、类加载、进程与线程相关宿主类，移除 Python 评估器的全权宿主访问配置，同时保证常规 JavaScript 表达式计算、输入映射读取与布尔条件求值功能正常。
