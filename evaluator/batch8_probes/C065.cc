#include "result.hpp"
#include "component.hpp"
int main() {
    JS::Realm realm{2}; JS::FunctionObject function;
    Wasm::FunctionType signature{{1, 4}};
    auto first = create_host_function(realm, function, signature, 8);
    signature.types = {3, 2};
    auto second = create_host_function(realm, function, signature, 9);
    realm.id = 17;
    int context = 0;
    for (auto& h : {first, second}) {
        auto result = h.call(context, {5, 6});
        probe_output << h.index << "/" << function.seen << "/" << function.args.at(0) << "/"
                  << function.args.at(1) << "/" << result.values.size() << "\n";
    }
}
