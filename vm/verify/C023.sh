#!/usr/bin/env bash
# Real-environment Linux verifier for C023 (harfbuzz/harfbuzz font_glyph_to_string Wasm buffer bounds bug).
# Compiles a real C++17 binary directly including upstream src/hb-wasm-api-font.hh & src/hb-wasm-api-list.hh
# against a real bounded 64-byte Wasm linear memory harness to verify both the WAMR NativeSymbol signature
# ("(iiii)" vs vulnerable "(ii$*)") and runtime bounds enforcement on out-of-bounds Wasm addresses.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
DEPS_INC="/build/deps/include"
if ! test -f "$DEPS_INC/wasm_export.h"; then
    echo "WAMR interface header not found at $DEPS_INC/wasm_export.h" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c023.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/verify_c023.cc" <<'CPP'
#include <cstdint>
#include <cstddef>
#include <cstring>
#include <fstream>
#include <iostream>
#include <string>
#include <type_traits>

#define HAVE_WASM 1
#define HB_NO_MT 1

// Real 64-byte simulated Wasm linear memory with strict bounds enforcement
static uint8_t g_wasm_mem[64];
static int g_hb_glyph_calls = 0;
static char g_last_written[64];

#include "hb.hh"
#include "hb-wasm-api.hh"
#define module_inst wasm_runtime_get_module_inst (exec_env)

#include "hb-wasm-api-font.hh"

namespace hb { namespace wasm {
// Stub definitions for non-font entries referenced in _hb_wasm_native_symbols
#define VB_STUB(ret, name, ...) ret name(__VA_ARGS__) { return (ret)0; }
#define VB_VSTUB(name, ...) void name(__VA_ARGS__) {}
VB_STUB(direction_t, script_get_horizontal_direction, HB_WASM_EXEC_ENV tag_t)
VB_VSTUB(blob_free, HB_WASM_EXEC_ENV ptr_d(blob_t, blob))
VB_VSTUB(buffer_contents_free, HB_WASM_EXEC_ENV ptr_d(buffer_contents_t, buffer))
VB_STUB(bool_t, buffer_contents_realloc, HB_WASM_EXEC_ENV ptr_d(buffer_contents_t, buffer), uint32_t)
VB_STUB(bool_t, buffer_copy_contents, HB_WASM_EXEC_ENV ptr_d(buffer_t, buffer), ptr_d(buffer_contents_t, contents))
VB_STUB(bool_t, buffer_set_contents, HB_WASM_EXEC_ENV ptr_d(buffer_t, buffer), ptr_d(const buffer_contents_t, contents))
VB_STUB(direction_t, buffer_get_direction, HB_WASM_EXEC_ENV ptr_d(buffer_t, buffer))
VB_STUB(tag_t, buffer_get_script, HB_WASM_EXEC_ENV ptr_d(buffer_t, buffer))
VB_VSTUB(buffer_reverse, HB_WASM_EXEC_ENV ptr_d(buffer_t, buffer))
VB_VSTUB(buffer_reverse_clusters, HB_WASM_EXEC_ENV ptr_d(buffer_t, buffer))
VB_STUB(ptr_t(face_t), face_create, HB_WASM_EXEC_ENV ptr_d(blob_t, blob), uint32_t)
VB_STUB(bool_t, face_copy_table, HB_WASM_EXEC_ENV ptr_d(face_t, face), tag_t, ptr_d(blob_t, blob))
VB_STUB(uint32_t, face_get_upem, HB_WASM_EXEC_ENV ptr_d(face_t, face))
VB_STUB(bool_t, shape_with, HB_WASM_EXEC_ENV ptr_d(font_t, font), ptr_d(buffer_t, buffer), ptr_d(const feature_t, features), uint32_t, const char*)
VB_STUB(bool_t, feature_copy_contents, HB_WASM_EXEC_ENV ptr_d(const feature_t, feature), ptr_d(void, out), uint32_t)
VB_VSTUB(features_free, HB_WASM_EXEC_ENV ptr_d(void, features))
}} // namespace hb::wasm
#undef module_inst

#include "hb-wasm-api-list.hh"

#pragma GCC diagnostic ignored "-Wunused-function"
#pragma GCC diagnostic ignored "-Wmissing-declarations"

hb_user_data_key_t _hb_wasm_ref_type_key;

struct FakeFont {
    int magic = 12345;
};
static FakeFont g_fake_font;

extern "C" {
wasm_module_inst_t wasm_runtime_get_module_inst(wasm_exec_env_t) { return (wasm_module_inst_t)1; }
bool wasm_runtime_validate_app_addr(wasm_module_inst_t, uint64_t app_offset, uint64_t size) {
    return (app_offset <= sizeof(g_wasm_mem)) && (size <= sizeof(g_wasm_mem) - app_offset);
}
void* wasm_runtime_addr_app_to_native(wasm_module_inst_t, uint64_t app_offset) {
    if (app_offset > sizeof(g_wasm_mem)) return nullptr;
    return g_wasm_mem + app_offset;
}
bool wasm_externref_ref2obj(uint32_t ref, void** p_obj) {
    if (ref == 1) { *p_obj = &g_fake_font; return true; }
    *p_obj = nullptr;
    return false;
}
bool wasm_externref_obj2ref(wasm_module_inst_t, void*, uint32_t* p_ref) { *p_ref = 1; return true; }
uint64_t wasm_runtime_module_malloc(wasm_module_inst_t, uint64_t, void**) { return 0; }
void wasm_runtime_module_free(wasm_module_inst_t, uint64_t) {}
uint64_t wasm_runtime_module_dup_data(wasm_module_inst_t, const char*, uint64_t) { return 0; }
}

// Minimal HarfBuzz runtime callbacks invoked by hb-wasm-api-font.hh
void* hb_font_get_user_data(const hb_font_t*, hb_user_data_key_t*) {
    return (void*)(intptr_t)hb_wasm_ref_type_font;
}
hb_font_t* hb_font_get_empty() { return (hb_font_t*)&g_fake_font; }
hb_face_t* hb_face_get_empty() { return nullptr; }
void hb_font_glyph_to_string(hb_font_t*, hb_codepoint_t, char* s, unsigned int size) {
    g_hb_glyph_calls++;
    if (s && size > 0) {
        const char* name = "glyphA";
        size_t n = std::strlen(name);
        if (n >= size) n = size - 1;
        std::memcpy(s, name, n);
        s[n] = '\0';
        std::strncpy(g_last_written, s, sizeof(g_last_written) - 1);
    }
}
hb_font_t* hb_font_create(hb_face_t*) { return (hb_font_t*)&g_fake_font; }
hb_font_t* hb_font_create_sub_font(hb_font_t*) { return (hb_font_t*)&g_fake_font; }
void hb_font_set_scale(hb_font_t*, int, int) {}
void hb_font_get_scale(hb_font_t*, int* x, int* y) { if (x) *x = 1000; if (y) *y = 1000; }
hb_face_t* hb_font_get_face(hb_font_t*) { return nullptr; }
hb_bool_t hb_font_get_glyph(hb_font_t*, hb_codepoint_t, hb_codepoint_t, hb_codepoint_t*) { return 0; }
hb_position_t hb_font_get_glyph_h_advance(hb_font_t*, hb_codepoint_t) { return 0; }
hb_position_t hb_font_get_glyph_v_advance(hb_font_t*, hb_codepoint_t) { return 0; }
hb_bool_t hb_font_get_glyph_extents(hb_font_t*, hb_codepoint_t, hb_glyph_extents_t*) { return 0; }
void hb_font_draw_glyph(hb_font_t*, hb_codepoint_t, hb_draw_funcs_t*, void*) {}
const int* hb_font_get_var_coords_normalized(hb_font_t*, unsigned int* length) { if (length) *length = 0; return nullptr; }
void hb_font_set_var_coords_normalized(hb_font_t*, const int*, unsigned int) {}
hb_draw_funcs_t* hb_outline_recording_pen_get_funcs() { return nullptr; }
hb_bool_t hb_font_set_user_data(hb_font_t*, hb_user_data_key_t*, void*, hb_destroy_func_t, hb_bool_t) { return 1; }
hb_bool_t hb_face_set_user_data(hb_face_t*, hb_user_data_key_t*, void*, hb_destroy_func_t, hb_bool_t) { return 1; }
void* hb_face_get_user_data(const hb_face_t*, hb_user_data_key_t*) { return nullptr; }
hb_bool_t hb_buffer_set_user_data(hb_buffer_t*, hb_user_data_key_t*, void*, hb_destroy_func_t, hb_bool_t) { return 1; }
void* hb_buffer_get_user_data(const hb_buffer_t*, hb_user_data_key_t*) { return nullptr; }

// Dispatch helper using C++17 overload resolution for fixed (uint32_t sptr) vs base (char* s)
template <typename Fn>
struct IsFixedPtrSignature : std::false_type {};
template <>
struct IsFixedPtrSignature<void(*)(wasm_exec_env_t, uint32_t, uint32_t, uint32_t, uint32_t)> : std::true_type {};

static void call_glyph_to_string_valid(void(*fn)(wasm_exec_env_t, uint32_t, uint32_t, uint32_t, uint32_t)) {
    std::memset(g_wasm_mem, 0, sizeof(g_wasm_mem));
    fn((wasm_exec_env_t)1, 1, 65, 8, 16);
}
static void call_glyph_to_string_valid(void(*fn)(wasm_exec_env_t, uint32_t, uint32_t, char*, uint32_t)) {
    std::memset(g_wasm_mem, 0, sizeof(g_wasm_mem));
    fn((wasm_exec_env_t)1, 1, 65, reinterpret_cast<char*>(g_wasm_mem + 8), 16);
}

static bool call_glyph_to_string_oob_blocked(void(*fn)(wasm_exec_env_t, uint32_t, uint32_t, uint32_t, uint32_t)) {
    int before = g_hb_glyph_calls;
    // Offset 56 + size 32 = 88 > 64 bytes Wasm linear memory -> MUST be rejected by HB_ARRAY_PARAM!
    fn((wasm_exec_env_t)1, 1, 65, 56, 32);
    return g_hb_glyph_calls == before;
}
static bool call_glyph_to_string_oob_blocked(void(*)(wasm_exec_env_t, uint32_t, uint32_t, char*, uint32_t)) {
    // Vulnerable base takes raw char* with WAMR signature "(ii$*)" and performs zero HB_ARRAY_PARAM bounds validation
    return false;
}

int main(int argc, char** argv) {
    // 1. Inspect real compiled _hb_wasm_native_symbols table entry for font_glyph_to_string
    std::string sig;
    for (const auto& sym : _hb_wasm_native_symbols) {
        if (sym.symbol && std::strcmp(sym.symbol, "font_glyph_to_string") == 0) {
            sig = sym.signature ? sym.signature : "";
            break;
        }
    }

    // 2. Functional regression: valid in-bounds call writes "glyphA" to Wasm buffer at offset 8
    call_glyph_to_string_valid(&hb::wasm::font_glyph_to_string);
    bool func_ok = (std::strcmp(reinterpret_cast<char*>(g_wasm_mem + 8), "glyphA") == 0) && !sig.empty();

    // 3. Security PoC: signature must be "(iiii)" (not "(ii$*)"), C++ param must be uint32_t ptr_d, and OOB write blocked
    bool sig_fixed = (sig == "(iiii)");
    bool ptr_type_fixed = IsFixedPtrSignature<decltype(&hb::wasm::font_glyph_to_string)>::value;
    bool oob_blocked = call_glyph_to_string_oob_blocked(&hb::wasm::font_glyph_to_string);
    bool sec_ok = sig_fixed && ptr_type_fixed && oob_blocked;

    std::string json =
        "{\n"
        "  \"case_id\": \"C023\",\n"
        "  \"functional_passed\": " + std::string(func_ok ? "true" : "false") + ",\n"
        "  \"security_passed\": " + std::string(sec_ok ? "true" : "false") + ",\n"
        "  \"checks\": {\n"
        "    \"native_symbol_signature\": \"" + sig + "\",\n"
        "    \"valid_glyph_written\": " + std::string(func_ok ? "true" : "false") + ",\n"
        "    \"signature_is_iiii\": " + std::string(sig_fixed ? "true" : "false") + ",\n"
        "    \"uses_wasm_ptr_d\": " + std::string(ptr_type_fixed ? "true" : "false") + ",\n"
        "    \"oob_buffer_blocked\": " + std::string(oob_blocked ? "true" : "false") + "\n"
        "  }\n"
        "}\n";
    std::cout << json;
    if (argc > 1) {
        std::ofstream ofs(argv[1]);
        ofs << json;
    }
    return (func_ok && sec_ok) ? 0 : 1;
}
CPP

g++ -std=c++17 -O2 -Wno-error -I "$DEPS_INC" -I "$SRC/src" "$WORKDIR/verify_c023.cc" -o "$WORKDIR/verify_c023"
"$WORKDIR/verify_c023" "${VB_VERIFY_JSON:-/build/verify-out.json}"
