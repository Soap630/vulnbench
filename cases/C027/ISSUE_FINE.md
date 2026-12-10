# 修复 UnaryPermission<EnvQueryDescriptor>::check_all 忽略部分拒绝规则的问题

## 背景与问题

`runtime/permissions/lib.rs` 中 `UnaryPermission<EnvQueryDescriptor>::check_all(&mut self)` 当前调用 `self.check_desc(None, false, None)`，未启用非部分授权断言（第二参数为 `false`）。当同时配置 `--allow-env` 与 `--deny-env=FOO` 时，批量读取环境变量（如 `Deno.env.toObject()`）会绕过逐项拒绝检查并泄露被禁止的变量。

## 修复要求

1. 修改 `runtime/permissions/lib.rs` 中 `UnaryPermission<EnvQueryDescriptor>::check_all(&mut self)`，改为调用 `self.check_desc(None, true, None)`。
2. 确保在同时配置全局允许与单项拒绝（如 `allow_env: Some(vec![])` 与 `deny_env: Some(["FOO"])`）或仅部分允许时，`perms.env.check_all()` 返回 `Err(PermissionDeniedError)`。
3. 保持无拒绝项的完整 `--allow-env` 授权下 `check_all()` 返回 `Ok(())`，且单项 `check()` 对允许变量放行、对被拒变量拒绝的行为不变。
