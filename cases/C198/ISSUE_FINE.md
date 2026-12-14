# 在 Wasmtime 的 crates/wasi 中为读取类与随机数宿主 API 强制实施单次分配上限

## 背景与问题

在 `crates/wasi` 的 `p2/filesystem.rs`、`p2/host/filesystem.rs`、`p2/host/random.rs`、`p2/tcp.rs`、`p2/host/udp.rs`、`cli/file.rs` 与 `random.rs` 中：
1. `FileInputStream::blocking_read`、`HostDescriptor::read`、`TcpReader`、`File` 等读取实现直接按客户机请求的 `size` / `len` 分配 `BytesMut` 或 `vec![0; len]`，未进行单次分配上限截断；
2. `WasiRandomCtx` 的 `get_random_bytes` 与 `get_insecure_random_bytes` 未校验请求长度上限，允许客户机请求任意大的随机字节切片。

## 修复要求

1. 在 `crates/wasi/src/lib.rs` 中定义宿主单次读取分配上限常量（`MAX_READ_SIZE_ALLOC = 64 * 1024`），并在文件系统、管道、TCP/UDP 与 CLI 文件读取路径中对每次分配大小施加 `.min(crate::MAX_READ_SIZE_ALLOC)` 上限。
2. 在 `crates/wasi/src/random.rs` 与 `crates/wasi/src/p2/host/random.rs` 中为 `WasiRandomCtx` 增加默认最大长度限制（并在 `WasiCtxBuilder` 提供配置方法），当 `len > self.max_size` 时直接返回错误。
3. 保持小尺寸文件读取（如 4 KiB）与小尺寸随机字节请求（如 32 字节）的正常功能无回归。
