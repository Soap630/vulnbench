# 修复 pam-rs 中 PamHandle::get_user 向 C FFI 传入不可变引用导致的未定义行为

## 背景与问题

在 `pam/src/module.rs` 中：
1. `extern "C"` 块内将 `pam_get_user` 声明为 `fn pam_get_user(pamh: *const PamHandle, user: &*mut c_char, prompt: *const c_char) -> PamResultCode;`。
2. `PamHandle::get_user` 初始化 `let ptr: *mut c_char = std::ptr::null_mut();` 后将共享引用 `&ptr` 传给 `pam_get_user`。
3. Rust 对 `&T` 赋予 LLVM `noalias readonly` 属性，优化器据此认定 `ptr` 在 `pam_get_user` 调用后仍为 `null`，从而在 `--release` 编译下将 `!ptr.is_null()` 折叠为 `false` 并返回 `Err(PAM_SUCCESS)`，触发严重的 FFI 内存安全与逻辑失效。

## 修复要求

1. 将 `pam/src/module.rs` 中 `extern "C"` 声明的 `pam_get_user` 参数 `user` 改为 `&mut *const c_char`（或等效可变出参指针）。
2. 在 `PamHandle::get_user` 中将 `ptr` 声明为 `let mut ptr: *const c_char = std::ptr::null();`（或 `null_mut()`）并传入 `&mut ptr`。
3. 保持 `pam-bindings` 在 `--release` 模式下正常编译，且链接真实 `libpam.so.0` 时 `PamHandle::get_user` 正确返回 `Ok(username)` 并在 PAM 错误时返回对应 `Err(PamResultCode)`。
