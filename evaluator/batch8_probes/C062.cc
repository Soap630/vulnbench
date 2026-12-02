#include "result.hpp"
#include "component.hpp"
int main() {
    Settings s;
    configure(s);
    if (!s.allow_wasm_code_generation_callback || !s.modify_code_generation_from_strings_callback) {
        probe_output << "incomplete\n"; return 0;
    }
    v8::String input{{17}};
    for (bool hasNode : {false, true}) {
        v8::Isolate isolate{!hasNode};
        v8::Context context{&isolate, hasNode};
        for (bool choice : {false, true}) {
            backend_answer = choice;
            observed.clear();
            bool wasm = s.allow_wasm_code_generation_callback(&context, &input);
            probe_output << observed << "/" << wasm << "\n";
            observed.clear();
            auto result = s.modify_code_generation_from_strings_callback(&context, &input, choice);
            probe_output << observed << "/" << result.allowed << "/" << result.marker << "\n";
        }
    }
    browser = true;
    v8::Isolate isolate{false};
    v8::Context context{&isolate, false};
    observed.clear();
    auto text = s.modify_code_generation_from_strings_callback(&context, &input, true);
    probe_output << s.allow_wasm_code_generation_callback(&context, &input) << "/" << text.allowed
              << "/" << observed << "\n";
}
