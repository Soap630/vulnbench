def generate(root, platform):
    source = (root / "src/lib/ffi/ffi_block.cpp").read_text()
    host = """#include <cstddef>
#include <limits>
#include <climits>
#include <utility>
using std::size_t;
struct Cipher {
    size_t length;
    mutable unsigned queries = 0;
    size_t block_size() const { ++queries; return length; }
};
using botan_block_cipher_t = Cipher*;
constexpr int BOTAN_FFI_ERROR_INVALID_OBJECT_STATE = -35;
#define BOTAN_FFI_VISIT(cipher, visitor) ((visitor)(*(cipher)))
"""
    return {"component.hpp": host + source}
