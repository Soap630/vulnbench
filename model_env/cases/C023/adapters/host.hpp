#include <cstdint>
using codepoint_t=uint32_t;
using font_t=int;
#define HB_WASM_API(ret,name) ret name
#define HB_WASM_EXEC_ENV
#define ptr_d(type,name) type* name
#define HB_REF2OBJ(font)
static uint32_t checked_size;
#define HB_ARRAY_PARAM(type,ptr,len) do { checked_size=(len); } while (0)
#define unlikely(expr) (expr)
static uint32_t recorded_size;
inline void hb_font_glyph_to_string(font_t*,codepoint_t,char*,uint32_t size){recorded_size=size;}
