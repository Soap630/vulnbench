# 在 wasmtime-environ 的 FACT 跳板生成器中统一校验源字符串字节长度以防止转码溢出

## 背景与问题

在 `crates/environ/src/fact/trampoline.rs` 中：
1. `Compiler::transcode_string` 与 `string_to_utf8` / `string_to_utf16` 等转码分支中，部分路径使用目标编码（`dst_enc`）调用 `validate_string_length` 后直接对源长度左移 `<< 1` 计算 `src_byte_len`，或漏检源编码（`src_enc`）的长度上限，导致 UTF-16 源字符串长度超过 `MAX_STRING_BYTE_LENGTH / 2` 时左移溢出并在转码阶段越界写入。
2. `crates/environ/src/string_pool.rs` 中也存在与字符串池索引/长度校验相关的边界问题。

## 修复要求

1. 在 `crates/environ/src/fact/trampoline.rs` 中抽取并使用 `source_string_byte_len(src, src_enc, src_mem_opts)`，在对源长度执行位左移前先按源编码 `src_enc` 调用 `validate_string_length(src, src_enc)` 确保字节长度计算绝不溢出。
2. 同步修复 `crates/environ/src/string_pool.rs` 中的长度与索引边界校验。
3. 保证常规 UTF-8/UTF-16/Latin1+UTF-16 组件模型字符串转码跳板生成及 `wasmtime-environ` 单元测试全部通过。
