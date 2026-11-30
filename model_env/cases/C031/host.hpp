// A root is an integer ticket to a shared host value. No Wasm runtime is loaded.
#include <any>
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <map>
#include <memory>
#include <utility>

namespace wasmtime {
struct Store {
    struct Context {
        void* ptr = nullptr;
        void* raw_context() const { return ptr; }
    };
};
struct wasmtime_externref_t { unsigned ticket = 0; };

inline std::map<unsigned, std::shared_ptr<void>> roots;
inline unsigned next_ticket = 1;
inline unsigned invalid_unroots = 0;

inline bool wasmtime_externref_new(void*, void* data, void (*release)(void*),
                                   wasmtime_externref_t* out) {
    out->ticket = next_ticket++;
    roots.emplace(out->ticket, std::shared_ptr<void>(data, release));
    return true;
}
inline void wasmtime_externref_clone(const wasmtime_externref_t* src, wasmtime_externref_t* dst) {
    if (!src->ticket) { dst->ticket = 0; return; }
    auto value = roots.at(src->ticket);
    dst->ticket = next_ticket++;
    roots.emplace(dst->ticket, std::move(value));
}
inline void wasmtime_externref_unroot(wasmtime_externref_t* ref) {
    if (ref->ticket && roots.erase(ref->ticket) == 0) ++invalid_unroots;
    ref->ticket = 0;
}
inline void wasmtime_externref_clone(void*, const wasmtime_externref_t* src, wasmtime_externref_t* dst) {
    wasmtime_externref_clone(src, dst);
}
inline void wasmtime_externref_unroot(void*, wasmtime_externref_t* ref) {
    wasmtime_externref_unroot(ref);
}
inline void wasmtime_externref_set_null(wasmtime_externref_t* ref) { ref->ticket = 0; }
inline uint32_t wasmtime_externref_to_raw(void*, const wasmtime_externref_t* ref) { return ref->ticket; }
inline void* wasmtime_externref_data(void*, const wasmtime_externref_t* ref) {
    return roots.at(ref->ticket).get();
}
}
