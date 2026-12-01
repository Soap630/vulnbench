#include <iostream>
#include <string>

namespace v8 {
    template<class T> using Local = T*;
    struct Isolate { bool node; };
    struct Context { Isolate* isolate; bool node; Isolate* GetIsolate() { return isolate; } };
    struct Value { int id; };
    struct String : Value {
        static String* Empty(Isolate*) { static String empty{{0}}; return &empty; }
    };
    struct ModifyCodeGenerationFromStringsResult { bool allowed; int marker; };
}
inline std::string observed;
inline bool browser = false;
inline bool backend_answer = true;
inline bool record(const char* name, v8::Value* value) {
    observed = std::string(name) + "/" + std::to_string(value->id);
    return backend_answer;
}
namespace node {
    struct Environment {
        template<class T> static Environment* GetCurrent(T* ptr) {
            static Environment current; return ptr->node ? &current : nullptr;
        }
    };
    inline bool AllowWasmCodeGenerationCallback(v8::Context*, v8::String* value) {
        return record("node-wasm", value);
    }
    inline v8::ModifyCodeGenerationFromStringsResult ModifyCodeGenerationFromStrings(
        v8::Context*, v8::Value* value, bool like) {
        return {record("node-text", value), like ? 11 : 12};
    }
}
namespace blink {
    struct V8Initializer {
        static bool WasmCodeGenerationCheckCallbackInMainThread(v8::Context*, v8::String* value) {
            return record("blink-wasm", value);
        }
        static v8::ModifyCodeGenerationFromStringsResult CodeGenerationCheckCallbackInMainThread(
                v8::Context*, v8::Value* value, bool like) {
            return {record("blink-text", value), like ? 21 : 22};
        }
    };
}
namespace gin_helper { struct Locker { static bool IsBrowserProcess() { return browser; } }; }
#define NOTREACHED() ((void)0)

struct Settings {
    bool (*allow_wasm_code_generation_callback)(v8::Context*, v8::String*) = nullptr;
    v8::ModifyCodeGenerationFromStringsResult (*modify_code_generation_from_strings_callback)(
        v8::Context*, v8::Value*, bool) = nullptr;
};
