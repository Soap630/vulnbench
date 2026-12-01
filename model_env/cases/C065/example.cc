#include "component.hpp"
int main() {
    JS::Realm realm{4}; JS::FunctionObject function; Wasm::FunctionType signature{{2}};
    auto host = create_host_function(realm, function, signature, 5);
    int context = 0;
    host.call(context, {3});
    std::cout << host.index << " " << function.args.at(0) << "\n";
}
