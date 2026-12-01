#include "component.hpp"
int main() {
    Settings settings;
    configure(settings);
    std::cout << "Wasm callback registered: " << (settings.allow_wasm_code_generation_callback != nullptr) << "\n";
}
