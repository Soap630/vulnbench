#include <functional>
#include <iostream>
#include <string>
#include <vector>
template<class T, int> using Vector = std::vector<T>;
namespace GC {
    template<class T, int> struct RootVector {
        std::vector<T> values;
        void append(T v) { values.push_back(v); }
        const std::vector<T>& span() const { return values; }
    };
}
namespace JS {
    using Value = int;
    struct Realm { int id; int& vm() { return id; } };
    struct FunctionObject { int seen = -1; std::vector<int> args; };
    inline int js_undefined() { return 0; }
    inline int call(int vm, FunctionObject& f, int, const std::vector<int>& args) {
        f.seen = vm; f.args = args; return 0;
    }
}
namespace Wasm {
    constexpr int ArgumentsStaticSize = 2, ResultsStaticSize = 0;
    using Value = int;
    struct Result { std::vector<Value> values; };
    struct FunctionType {
        std::vector<int> types;
        const std::vector<int>& parameters() const { return types; }
    };
    struct HostFunction {
        std::function<Result(int&, std::vector<int>)> call;
        FunctionType signature;
        std::string index;
    };
}
struct ByteString { static std::string number(size_t value) { return std::to_string(value); } };
inline int to_js_value(JS::Realm&, int input, int param) { return 10 * input + param; }
#define TRY_OR_RETURN_TRAP(value) (value)
