# 在 crates/c-api/include/wasmtime/val.hh 中为 ExternRef 实现完整 RAII 语义

## 背景与问题

`crates/c-api/include/wasmtime/val.hh` 的 `wasmtime::ExternRef` 包装了 `wasmtime_externref_t`，但未自定义拷贝/移动构造、赋值与析构函数，仅提供需传 `Store::Context` 的手动 `clone()`/`unroot()`，导致按位浅拷贝与 GC 根泄漏。

## 修复要求

1. 为 `wasmtime::ExternRef` 实现五法则 RAII：拷贝构造调用 `wasmtime_externref_clone(&other.val, &val)`；拷贝赋值先 `unroot(&val)` 再 `clone`；移动构造转移 `val` 并调用 `wasmtime_externref_set_null(&other.val)`；移动赋值先 `unroot(&val)` 再转移并置空源对象；析构 `~ExternRef()` 调用 `wasmtime_externref_unroot(&val)`。
2. 对齐 `crates/c-api/include/wasmtime/val.h` 中无上下文参数的 C-API（2 参数 `wasmtime_externref_clone`、1 参数 `wasmtime_externref_unroot` 及 `wasmtime_externref_set_null`），移除旧手动 `clone`/`unroot`，提供 `ExternRef(Store::Context, std::any)`、`take_raw()` 与 `borrow_raw()`。
3. 确保拷贝、移动、赋值与析构后所有根恰好释放一次、无泄漏或重复释放，存活期间 `data()` 可正常读取宿主数据。
