# 修复 WASI p0/p1 中 fd_renumber 未关闭原目标描述符的资源泄漏

## 背景与问题

`crates/wasi/src/p1.rs` 的 `WasiSnapshotPreview1::fd_renumber` 当前为同步函数，直接覆盖 `st.descriptors.used` 中 `to` 槽位而未调用 `fd_close` 释放原宿主资源，也未预先校验 `from` 与 `to` 均存在；`crates/wasi/src/p0.rs` 的 `WasiUnstable::fd_renumber` 同步委托给它。循环 `path_open` + `fd_renumber` 会持续泄漏宿主资源。

## 修复要求

1. 在 `crates/wasi/src/p1.rs` 两处 `wiggle::from_witx!` 中将 `fd_renumber` 标为 `async`，并将 `WasiP1Ctx` 的 `fd_renumber` 改为 `async fn`。
2. 预先检查 `from` 与 `to` 均在 `st.descriptors.used` 中，缺失返回 `Errno::Badf`；`from == to` 直接返回 `Ok(())`。
3. `from != to` 时先 `self.fd_close(memory, to_fd).await?` 释放原目标资源，再将 `from` 移入 `to` 并把 `from` 放回 `free`。
4. 在 `crates/wasi/src/p0.rs` 两处 `wiggle::from_witx!` 同步标记 `fd_renumber` 为 `async`，使 `WasiUnstable::fd_renumber` 改为 `async fn` 并 `.await` `Snapshot1::fd_renumber`。
