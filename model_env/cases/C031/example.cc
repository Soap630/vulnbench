#include <iostream>
#include "component.hpp"
int main() {
    wasmtime::Store::Context store;
    wasmtime::ExternRef original(store, 42);
    auto copy = original;
    std::cout << std::any_cast<int>(copy.data(store)) << " roots=" << wasmtime::roots.size() << '\n';
}
