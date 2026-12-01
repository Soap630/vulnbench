/*
 * Copyright (c) 2021, Ali Mohammad Pur <mpfard@serenityos.org>
 * Copyright (c) 2023, Tim Flynn <trflynn89@serenityos.org>
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

Wasm::HostFunction create_host_function(JS::Realm& realm, JS::FunctionObject& function, Wasm::FunctionType const& type, size_t function_index)
{
    return Wasm::HostFunction {
        [&realm, &function, &type](auto&, auto arguments) -> Wasm::Result {
            auto& vm = realm.vm();
            GC::RootVector<JS::Value, Wasm::ArgumentsStaticSize> argument_values;
            size_t index = 0;
            for (auto& entry : arguments) {
                argument_values.append(to_js_value(realm, entry, type.parameters()[index]));
                ++index;
            }

            auto result = TRY_OR_RETURN_TRAP(JS::call(vm, function, JS::js_undefined(), argument_values.span()));

                return Wasm::Result { Vector<Wasm::Value, Wasm::ResultsStaticSize> {} };

        },
        type,
        ByteString::number(function_index),
    };
}
