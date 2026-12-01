#include "component.hpp"
#include <iostream>
int main() {
    Cipher cipher{16};
    std::cout << botan_block_cipher_block_size(&cipher) << "\n";
}
