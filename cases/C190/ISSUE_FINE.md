# 在 time crate 的 src/utc_offset.rs 中停用 Unix 平台不安全的 localtime_r/tzset FFI 调用

## 背景与问题

在 `src/utc_offset.rs` 的 `#[cfg(target_family = "unix")]` 分支中，`try_local_offset_at(datetime)` 通过 `unsafe` FFI 调用 `tzset()` 与 `libc::localtime_r(&timestamp, tm.as_mut_ptr())`。在多线程 Unix 程序中，该调用与并发 `setenv` 存在数据竞争并可能触发段错误。

## 修复要求

1. 在 `src/utc_offset.rs` 中修改 Unix 平台的 `try_local_offset_at`，停用不安全的 `tzset()` / `libc::localtime_r()` 调用并返回 `None`（使 `UtcOffset::try_local_offset_at`、`UtcOffset::try_current_local_offset` 与 `OffsetDateTime::try_now_local` 返回 `Err(IndeterminateOffset)`）。
2. 同步更新 `src/offset_date_time.rs`、`src/primitive_date_time.rs`、`src/lib.rs`、`src/format/format.rs`、`src/serde/timestamp.rs` 中的配套方法与弃用标记。
3. 保证显式偏移（`UtcOffset::hours(...)`）、UTC 当前时间、日期加减、格式化与解析等常规功能完全无回归。
