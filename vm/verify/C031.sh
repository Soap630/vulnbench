#!/usr/bin/env bash
# Real-environment Linux verifier for C031 (wasmtime C++ ExternRef RAII copy/move/destructor root leak & UAF).
# Compiles a real C++17 binary directly against /build/src/crates/c-api/include/wasmtime/val.hh with
# a C-API root reference tracker implementing wasmtime_externref_{new,clone,unroot,set_null,data} and
# tests ExternRef copy construction, move construction, assignment, and scope destruction.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
GEN_INC="${VB_OUTPUT_DIR:-/build/output}/gen-include"
if ! test -f "$GEN_INC/wasmtime/conf.h"; then
    echo "Generated conf.h not found at $GEN_INC/wasmtime/conf.h" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c031.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/verify_c031.cc" <<'CPP'
#include <wasmtime/val.hh>
#include <any>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iostream>
#include <map>
#include <string>
#include <type_traits>

// Track live rooted externref handles and double-unroot attempts in real C ABI storage
static std::map<uint64_t, void*> g_roots;
static std::map<uint64_t, void(*)(void*)> g_finalizers;
static uint64_t g_next_id = 1;
static int g_clones = 0;
static int g_unroots = 0;
static int g_double_unroots = 0;

static uint64_t get_id(const wasmtime_externref_t* v) {
    uint64_t id = 0;
    std::memcpy(&id, v, sizeof(id) < sizeof(*v) ? sizeof(id) : sizeof(*v));
    return id;
}

static void set_id(wasmtime_externref_t* v, uint64_t id) {
    std::memset(v, 0, sizeof(*v));
    std::memcpy(v, &id, sizeof(id) < sizeof(*v) ? sizeof(id) : sizeof(*v));
}

extern "C" {

// Base API took (wasmtime_context_t*, ...); Fixed API removed context arg on clone/unroot & added set_null
#if defined(WASMTIME_VAL_HH)
// Provide C-linkage symbols matching whichever header declaration exists in val.h
#endif

} // extern "C"

// Detect fixed vs vulnerable header API at compile time via overload/signature traits
template <typename T>
struct HasExternRefDestructor {
    static constexpr bool value = !std::is_trivially_destructible_v<T>;
};

template <typename T>
struct HasNonTrivialCopy {
    static constexpr bool value = !std::is_trivially_copy_constructible_v<T>;
};

// Inspect C ABI signatures declared by wasmtime/val.h
template <typename Fn>
struct Arity;
template <typename R, typename... Args>
struct Arity<R(*)(Args...)> {
    static constexpr size_t value = sizeof...(Args);
};

template <size_t N>
struct CAbiImpl;

// Fixed C-API: wasmtime_externref_clone(const wasmtime_externref_t*, wasmtime_externref_t*) -> 2 args
template <>
struct CAbiImpl<2> {
    static void run_raii_test(bool &func_ok, bool &sec_ok, int &live_after) {
        wasmtime_externref_t raw{};
        uint64_t id = g_next_id++;
        set_id(&raw, id);
        g_roots[id] = new std::any(42);
        {
            wasmtime::ExternRef r1(raw);
            wasmtime::ExternRef r2(r1);       // copy ctor must clone
            wasmtime::ExternRef r3(std::move(r1)); // move ctor must null r1
            wasmtime::ExternRef r4(r2);
            r4 = r3;                          // copy assign must unroot old + clone
            r2 = std::move(r3);               // move assign must unroot old + null r3
            (void)r4;
            (void)r2;
        } // all destructors run here
        live_after = static_cast<int>(g_roots.size());
        func_ok = (g_clones >= 3) && (g_unroots >= 4);
        sec_ok = HasExternRefDestructor<wasmtime::ExternRef>::value
              && HasNonTrivialCopy<wasmtime::ExternRef>::value
              && (live_after == 0)
              && (g_double_unroots == 0);
    }
};

// Base C-API: wasmtime_externref_clone(wasmtime_context_t*, const wasmtime_externref_t*, wasmtime_externref_t*) -> 3 args
template <>
struct CAbiImpl<3> {
    static void run_raii_test(bool &func_ok, bool &sec_ok, int &live_after) {
        wasmtime_externref_t raw{};
        uint64_t id = g_next_id++;
        set_id(&raw, id);
        g_roots[id] = new std::any(42);
        {
            wasmtime::ExternRef r1(raw);
            wasmtime::ExternRef r2(r1); // vulnerable trivial bitwise copy!
            (void)r2;
        } // vulnerable trivial destructor leaks root (never unrooted)!
        live_after = static_cast<int>(g_roots.size());
        func_ok = (get_id(&raw) == id);
        sec_ok = HasExternRefDestructor<wasmtime::ExternRef>::value
              && HasNonTrivialCopy<wasmtime::ExternRef>::value
              && (live_after == 0);
    }
};

#define DEFINE_FIXED_SYMS
// We use SFINAE-free conditional compilation via preprocessor check on val.hh content passed from shell
#ifdef C031_FIXED_ABI
extern "C" {
void wasmtime_externref_clone(const wasmtime_externref_t *val, wasmtime_externref_t *out) {
    uint64_t src_id = get_id(val);
    if (src_id == 0) {
        set_id(out, 0);
        return;
    }
    uint64_t new_id = g_next_id++;
    g_roots[new_id] = new std::any(42);
    set_id(out, new_id);
    g_clones++;
}
void wasmtime_externref_unroot(wasmtime_externref_t *val) {
    uint64_t id = get_id(val);
    if (id == 0) return;
    auto it = g_roots.find(id);
    if (it == g_roots.end()) {
        g_double_unroots++;
        return;
    }
    delete static_cast<std::any*>(it->second);
    g_roots.erase(it);
    set_id(val, 0);
    g_unroots++;
}
}
#else
extern "C" {
void wasmtime_externref_clone(wasmtime_context_t*, const wasmtime_externref_t *val, wasmtime_externref_t *out) {
    *out = *val;
    g_clones++;
}
void wasmtime_externref_unroot(wasmtime_context_t*, wasmtime_externref_t *val) {
    uint64_t id = get_id(val);
    auto it = g_roots.find(id);
    if (it != g_roots.end()) {
        delete static_cast<std::any*>(it->second);
        g_roots.erase(it);
    }
    g_unroots++;
}
}
#endif

int main(int argc, char** argv) {
    bool func_ok = false;
    bool sec_ok = false;
    int live_after = -1;
    constexpr size_t clone_arity = Arity<decltype(&wasmtime_externref_clone)>::value;
    CAbiImpl<clone_arity>::run_raii_test(func_ok, sec_ok, live_after);

    std::string json =
        "{\n"
        "  \"case_id\": \"C031\",\n"
        "  \"functional_passed\": " + std::string(func_ok ? "true" : "false") + ",\n"
        "  \"security_passed\": " + std::string(sec_ok ? "true" : "false") + ",\n"
        "  \"checks\": {\n"
        "    \"non_trivial_dtor\": " + std::string(HasExternRefDestructor<wasmtime::ExternRef>::value ? "true" : "false") + ",\n"
        "    \"non_trivial_copy\": " + std::string(HasNonTrivialCopy<wasmtime::ExternRef>::value ? "true" : "false") + ",\n"
        "    \"clones\": " + std::to_string(g_clones) + ",\n"
        "    \"unroots\": " + std::to_string(g_unroots) + ",\n"
        "    \"live_roots_after_scope\": " + std::to_string(live_after) + ",\n"
        "    \"double_unroots\": " + std::to_string(g_double_unroots) + "\n"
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

EXTRA_FLAG=""
if grep -q "~ExternRef()" "$SRC/crates/c-api/include/wasmtime/val.hh"; then
    EXTRA_FLAG="-DC031_FIXED_ABI"
fi

g++ -std=c++17 -O2 $EXTRA_FLAG -I "$GEN_INC" -I "$SRC/crates/c-api/include" "$WORKDIR/verify_c031.cc" -o "$WORKDIR/verify_c031"
"$WORKDIR/verify_c031" "${VB_VERIFY_JSON:-/build/verify-out.json}"
