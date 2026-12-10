# 在 crates/wasi-http/src/types_impl.rs 中为 HostFields::new 应用 field_size_limit

## 背景与问题

`crates/wasi-http/src/types_impl.rs` 的 `HostFields::new(&mut self)` 使用无上限的 `hyper::HeaderMap::new()` 初始化 `HostFields::Owned`，未读取 `WasiHttpCtx::field_size_limit`。Wasm 客体创建空字段后可通过 `append` 无限耗尽宿主内存。

## 修复要求

1. 在 `HostFields::new` 中每次读取 `self.ctx().field_size_limit`，用受限容器 `FieldMap::empty(limit)` 初始化 `HostFields::Owned`。
2. 确保 `set_field_size_limit` 或默认预算对 `append` 与 `from_list` 均生效，超限时返回 `Err` 或 `Ok(Err(_))`。
3. 保留单次 `self.table().push` 登记、句柄返回与 `[new_fields] pushing fields` 上下文，正常读写不受影响。
