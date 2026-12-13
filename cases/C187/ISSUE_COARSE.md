# 修复 WASI HTTP p3 响应体声明长度校验缺失与转发尾部头未过滤缺陷

## 问题描述

WebAssembly 运行时的 WASI HTTP p3 实现存在两类协议与策略边界缺陷：其一，当 guest 构造包含重复 `Content-Length` 头或直接拼接转发宿主响应体（spliced body）时，运行时未拒绝重复 `Content-Length`，且在响应体未达到声明长度即结束或超出长度时未能稳定触发长度不匹配错误；其二，转发宿主请求/响应体的 HTTP trailers 时未应用宿主配置的禁止头（forbidden header）过滤钩子，使敏感或被禁用的头部可借由 trailers 透传。

## 修复目标

在 `FieldMap` 与 `get_content_length` 中禁止多值 `Content-Length`，在 p3 `Limited` 响应体与 `Response::into_http` 中对宿主拼接体强制实施精确长度校验，并在请求与响应转发体上统一应用禁止头过滤，同时保持合法单值 `Content-Length` 与正常 HTTP 响应流处理无回归。
