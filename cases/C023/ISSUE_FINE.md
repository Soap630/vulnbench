# 修复 HarfBuzz Wasm font_glyph_to_string 签名错配与缓冲区越界写入

## 背景与问题

`src/hb-wasm-api.h` 与 `src/hb-wasm-api-font.hh` 将 `font_glyph_to_string` 输出缓冲声明为裸指针 `char *s`，而 `src/hb-wasm-api-list.hh` 在 `_hb_wasm_native_symbols` 中登记的 WAMR 签名为 `"(ii$*)"`。契约不一致且缺少线性内存区间校验，越界偏移与长度会直接传入 `hb_font_glyph_to_string()` 引发越界写入。

## 修复要求

1. 在 `src/hb-wasm-api.h` 与 `src/hb-wasm-api-font.hh` 中将第三个参数由 `char *s` 改为 `ptr_d(char, s)`，统一为 `(wasm_exec_env_t, uint32_t, uint32_t, uint32_t, uint32_t)` 签名。
2. 在 `src/hb-wasm-api-list.hh` 的 `_hb_wasm_native_symbols` 中将 `font_glyph_to_string` 的 `NATIVE_SYMBOL` 签名由 `"(ii$*)"` 改为 `"(iiii)"`。
3. 在 `src/hb-wasm-api-font.hh` 中用 `HB_ARRAY_PARAM (char, s, size)` 校验客体线性内存区间；若 `unlikely (!s)` 立即 `return` 不调用 `hb_font_glyph_to_string()`，同时保持合法区间正常写入。
