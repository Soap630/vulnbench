# 在 WASI P2/P3 systemtime_from 中执行溢出安全纳秒进位

## 背景与问题

`crates/wasi/src/p2/host/filesystem.rs`（`systemtime_from(wall_clock::Datetime)`）与 `crates/wasi/src/p3/filesystem/host.rs`（`systemtime_from(system_clock::Instant)`）直接用原始秒与 `t.nanoseconds` 调用 `core::time::Duration::new`。Rust 中 `Duration::new` 进位溢出 `u64` 会 panic，恶意 Wasm 客体传入极大秒数（如 `u64::MAX`、`i64::MAX`、`i64::MIN`）与 `nanoseconds >= 1_000_000_000` 可致宿主崩溃（DoS）。

## 修复要求

1. 在 `p2` 的 `systemtime_from` 中，先通过 `checked_add(u64::from(t.nanoseconds / 1_000_000_000)).ok_or(ErrorCode::Overflow)?` 进位，以 `t.nanoseconds % 1_000_000_000` 构造 `Duration` 再对 `UNIX_EPOCH` 执行 `checked_add`。
2. 在 `p3` 的 `systemtime_from` 中，对非负秒数（`checked_add`）与负秒数（`unsigned_abs` 进位后 `checked_sub`）两分支采用同等规范化。
3. 所有溢出输入均不 panic 并返回 `Err(ErrorCode::Overflow)`，保留常规正/负时间戳转换行为。
