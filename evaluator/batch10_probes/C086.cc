#include "result.hpp"
#include "component.hpp"
#include <limits>
#include <iostream>
int main() {
    const auto limit = static_cast<size_t>(std::numeric_limits<int>::max());
    for (size_t length : {size_t(0), size_t(1), size_t(16), limit, limit + 1, limit + 3}) {
        Cipher cipher{length};
        const int result = botan_block_cipher_block_size(&cipher);
        bool expected = length > 0 && length <= limit ? result == static_cast<int>(length)
                                                     : result == BOTAN_FFI_ERROR_INVALID_OBJECT_STATE;
        probe_output << (expected && cipher.queries == 1) << "\n";
    }
}
