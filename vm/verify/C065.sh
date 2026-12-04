#!/usr/bin/env bash
# Real-environment Linux verifier for C065 (LadybirdBrowser/ladybird Wasm HostFunction lambda capture UAF).
# Extracts real upstream `create_host_function` from /build/src/Libraries/LibWeb/WebAssembly/WebAssembly.cpp,
# compiles it with GCC 14 AddressSanitizer (-fsanitize=address) into a Linux x86_64 ELF binary, and invokes
# the returned Wasm::HostFunction after freeing the caller's Wasm::FunctionType object to trigger/verify UAF.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
WASM_CPP="$SRC/Libraries/LibWeb/WebAssembly/WebAssembly.cpp"
if ! test -f "$WASM_CPP"; then
    echo "Missing $WASM_CPP" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c065.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$WASM_CPP" "$WORKDIR/extracted_host_fn.inc" <<'PY'
import re, sys
from pathlib import Path

src = Path(sys.argv[1]).read_text(encoding="utf-8")
m = re.search(r"Wasm::HostFunction\s+create_host_function\s*\([^)]*\)\s*\{", src)
if not m:
    raise SystemExit("create_host_function not found in WebAssembly.cpp")
brace = src.find("{", m.end() - 1)
depth = 0
for i in range(brace, len(src)):
    if src[i] == "{":
        depth += 1
    elif src[i] == "}":
        depth -= 1
        if depth == 0:
            Path(sys.argv[2]).write_text(src[m.start():i + 1] + "\n", encoding="utf-8")
            break
PY

cat > "$WORKDIR/verify_c065.cpp" <<'CPP'
#include <cstddef>
#include <cstdint>
#include <functional>
#include <iostream>
#include <memory>
#include <string>
#include <utility>
#include <vector>

template <typename T, size_t = 0>
struct Vector : std::vector<T> {
    using std::vector<T>::vector;
    void append(T v) { this->push_back(std::move(v)); }
    bool is_empty() const { return this->empty(); }
    T const& first() const { return this->front(); }
    std::vector<T>& span() { return *this; }
    bool try_ensure_capacity(size_t n) { this->reserve(n); return true; }
};

template <typename T> T&& move(T& x) { return std::move(x); }

struct ByteString {
    std::string s;
    static ByteString number(size_t n) { return ByteString { std::to_string(n) }; }
};
struct Utf16String {
    static std::string formatted(const char* fmt, size_t) { return fmt; }
};

namespace GC {
template <typename T, size_t N = 0>
using RootVector = Vector<T, N>;
}

namespace JS {
struct Names { int iterator = 1; };
struct TypeError {};
enum class ErrorType { NotIterable };
struct VM {
    Names names;
    template <typename E, typename... Args>
    int throw_completion(Args&&...) { return -1; }
};
struct Realm {
    VM vm_;
    VM& vm() { return vm_; }
};
struct Value {
    int64_t val = 0;
    int* get_method(VM&, int) const { return nullptr; }
    std::string to_utf16_string_without_side_effects() const { return ""; }
};
inline Value js_undefined() { return Value { 0 }; }
struct FunctionObject {
    int64_t add = 10;
};
inline Value call(VM&, FunctionObject& fn, Value, std::vector<Value>& args) {
    int64_t sum = fn.add;
    for (auto& a : args) sum += a.val;
    return Value { sum };
}
inline int get_iterator_from_method(VM&, Value, int) { return 0; }
inline Vector<Value> iterator_to_list(VM&, int) { return {}; }
} // namespace JS

namespace Wasm {
static constexpr size_t ArgumentsStaticSize = 4;
static constexpr size_t ResultsStaticSize = 4;
struct Value {
    int64_t v = 0;
};
struct ValueType {
    int kind = 1;
};
struct FunctionType {
    Vector<ValueType> params_;
    Vector<ValueType> results_;
    Vector<ValueType> const& parameters() const { return params_; }
    Vector<ValueType> const& results() const { return results_; }
};
struct Trap {
    static Trap from_external_object(int) { return {}; }
};
struct Result {
    Vector<Value, ResultsStaticSize> values;
    Result(Vector<Value, ResultsStaticSize> v) : values(std::move(v)) {}
    Result(Trap) {}
};
struct Config {};
struct HostFunction {
    std::function<Result(Config&, Vector<Value>&)> fn;
    FunctionType type;
    ByteString name;
};
} // namespace Wasm

#define TRY_OR_RETURN_TRAP(expr) (expr)
#define TRY_OR_RETURN_OOM_TRAP(vm, expr) (void)(expr)

inline JS::Value to_js_value(JS::Realm&, Wasm::Value v, Wasm::ValueType t) {
    return JS::Value { v.v * t.kind };
}
inline Wasm::Value to_webassembly_value(JS::Realm&, JS::Value v, Wasm::ValueType t) {
    return Wasm::Value { v.val * t.kind };
}

#include "extracted_host_fn.inc"

int main(int argc, char** argv) {
    std::string mode = (argc > 1) ? argv[1] : "func";
    JS::Realm realm;
    JS::FunctionObject fn { 10 };
    Wasm::Config cfg;
    Vector<Wasm::Value> args { Wasm::Value { 32 } };

    if (mode == "func") {
        // Live FunctionType across call: must work on both base and fixed
        Wasm::FunctionType live_type { Vector<Wasm::ValueType> { {1} }, Vector<Wasm::ValueType> { {1} } };
        auto host_fn = create_host_function(realm, fn, live_type, 0);
        auto res = host_fn.fn(cfg, args);
        return (res.values.size() == 1 && res.values[0].v == 42) ? 0 : 1;
    } else {
        // Security PoC: heap-allocate FunctionType, create HostFunction, FREE FunctionType, then invoke lambda!
        // Under ASan (-fsanitize=address), base [&type] immediately aborts with heap-use-after-free!
        auto heap_type = std::make_unique<Wasm::FunctionType>(
            Wasm::FunctionType { Vector<Wasm::ValueType> { {1} }, Vector<Wasm::ValueType> { {1} } }
        );
        auto host_fn = create_host_function(realm, fn, *heap_type, 1);
        heap_type.reset(); // Freed BEFORE host_fn is called!
        auto res = host_fn.fn(cfg, args);
        return (res.values.size() == 1 && res.values[0].v == 42) ? 0 : 1;
    }
}
CPP

g++ -std=c++20 -O1 -g -fsanitize=address -fno-omit-frame-pointer -I "$WORKDIR" "$WORKDIR/verify_c065.cpp" -o "$WORKDIR/verify_c065"

FUNC_OK=false
if ASAN_OPTIONS=detect_leaks=0 "$WORKDIR/verify_c065" func >/dev/null 2>&1; then
    FUNC_OK=true
fi

SEC_OK=false
if ASAN_OPTIONS=detect_leaks=0 "$WORKDIR/verify_c065" sec >/dev/null 2>&1; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
out_json = Path(sys.argv[3])
report = {
    "case_id": "C065",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "live_function_type_call_ok": func_ok,
        "freed_function_type_no_asan_uaf": sec_ok,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
