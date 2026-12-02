#include "result.hpp"
#include "component.hpp"
#include <iostream>
int main() {
    for (bool child : {true,false}) for (auto flags : {kNone,kPopups,kPropagatesToAuxiliaryBrowsingContexts}) {
        Frame f{child,flags}; auto inherited=kNone;
        probe_output << (check(&f,inherited)!=nullptr) << ":" << inherited << "\n";
    }
    auto inherited=kNone; probe_output << (check(nullptr,inherited)!=nullptr) << ":" << inherited << "\n";
}
