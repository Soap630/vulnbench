#include <iostream>
#include "component.hpp"
int main() {
    Bytes data{1, 2, 3};
    set_bytes("sample", data);
    std::cout << state.saved.at("sample").bytes().size() << " bytes\n";
}
