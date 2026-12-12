# 修复 Cloudflare Quiche 中 quiche_connection_id_iter_next 返回悬垂指针导致的释放后使用

## 背景与问题

在 `quiche/src/ffi.rs` 中：
1. `impl<'a> Iterator for ConnectionIdIter<'a>` 的 `next()` 方法对 `self.cids.get(self.index)` 调用了 `v.clone()`，返回拥有独立堆分配的临时 `ConnectionId<'a>`。
2. `quiche_connection_id_iter_next(iter, out, out_len)` 执行 `if let Some(conn_id) = iter.next()`，将 `conn_id.as_ref().as_ptr()` 赋给 `*out`，随后 `conn_id` 在 `if let` 作用域结束时立即 `drop`，导致 `*out` 成为悬垂指针。

## 修复要求

1. 移除 `ConnectionIdIter` 上返回克隆值的 `Iterator` 实现，在 `quiche_connection_id_iter_next` 中直接索引 `iter.cids.get(iter.index)` 获取对迭代器自有元素的借用并递增 `iter.index`。
2. 保证 `*out` 与 `*out_len` 指向迭代器自身存储的有效字节，在调用 `quiche_connection_id_iter_free` 之前始终有效且不被释放。
3. 保持迭代器空集返回 `false`、多元素按顺序遍历及耗尽后返回 `false` 的常规功能行为。
