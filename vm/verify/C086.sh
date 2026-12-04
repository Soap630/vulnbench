#!/usr/bin/env bash
# Real-environment Linux verifier for C086 (randombit/botan botan_block_cipher_block_size overflow/zero check).
# Zero mocks: links against the freshly compiled libbotan-3.a static library on Debian amd64,
# runs real AES-128 FFI round-trip, and tests real botan_block_cipher_block_size() on bs=0 and bs=INT_MAX+1.
set -euo pipefail

LIB="${VB_OUTPUT_DIR:-/build/output}/libbotan-3.a"
INC="${VB_OUTPUT_DIR:-/build/output}/include"
if ! test -s "$LIB"; then
    echo "Compiled libbotan-3.a not found at $LIB" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c086.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/verify_c086.cpp" <<'CPP'
#include <botan/block_cipher.h>
#include <botan/ffi.h>
#include <botan/internal/ffi_util.h>
#include <climits>
#include <cstring>
#include <fstream>
#include <iostream>
#include <memory>
#include <string>

extern "C" {
BOTAN_FFI_DECLARE_STRUCT(botan_block_cipher_struct, Botan::BlockCipher, 0x64C29716);
}

class AdversarialBlockCipher final : public Botan::BlockCipher {
   public:
      explicit AdversarialBlockCipher(size_t bs) : m_bs(bs) {}
      size_t block_size() const override { return m_bs; }
      void encrypt_n(const uint8_t[], uint8_t[], size_t) const override {}
      void decrypt_n(const uint8_t[], uint8_t[], size_t) const override {}
      void clear() override {}
      std::string name() const override { return "Adversarial"; }
      std::unique_ptr<Botan::BlockCipher> new_object() const override {
         return std::make_unique<AdversarialBlockCipher>(m_bs);
      }
      Botan::Key_Length_Specification key_spec() const override { return Botan::Key_Length_Specification(16); }
      bool has_keying_material() const override { return true; }
   private:
      void key_schedule(std::span<const uint8_t>) override {}
      size_t m_bs;
};

int main(int argc, char** argv) {
   // 1. Functional regression: real AES-128 FFI init + block_size + encrypt/decrypt round-trip
   botan_block_cipher_t aes = nullptr;
   bool aes_init_ok = (botan_block_cipher_init(&aes, "AES-128") == BOTAN_FFI_SUCCESS);
   int aes_bs = aes_init_ok ? botan_block_cipher_block_size(aes) : -1;
   uint8_t key[16] = {1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16};
   uint8_t pt[16] = {'v','u','l','n','b','e','n','c','h','-','c','0','8','6','!','!'};
   uint8_t ct[16] = {0}, rt[16] = {0};
   bool roundtrip_ok = false;
   if(aes_init_ok && aes_bs == 16) {
      if(botan_block_cipher_set_key(aes, key, 16) == BOTAN_FFI_SUCCESS &&
         botan_block_cipher_encrypt_blocks(aes, pt, ct, 1) == BOTAN_FFI_SUCCESS &&
         botan_block_cipher_decrypt_blocks(aes, ct, rt, 1) == BOTAN_FFI_SUCCESS &&
         std::memcmp(pt, rt, 16) == 0) {
         roundtrip_ok = true;
      }
   }
   if(aes) {
      botan_block_cipher_destroy(aes);
   }
   bool func_ok = aes_init_ok && (aes_bs == 16) && roundtrip_ok;

   // 2. Security PoC: block_size()==0 and block_size()==INT_MAX+1 MUST return BOTAN_FFI_ERROR_INVALID_OBJECT_STATE
   auto zero_wrap = std::make_unique<botan_block_cipher_struct>(std::make_unique<AdversarialBlockCipher>(0));
   int zero_rc = botan_block_cipher_block_size(zero_wrap.get());

   size_t huge_bs = static_cast<size_t>(INT_MAX) + 1ULL;
   auto huge_wrap = std::make_unique<botan_block_cipher_struct>(std::make_unique<AdversarialBlockCipher>(huge_bs));
   int huge_rc = botan_block_cipher_block_size(huge_wrap.get());

   bool zero_rejected = (zero_rc == BOTAN_FFI_ERROR_INVALID_OBJECT_STATE);
   bool overflow_rejected = (huge_rc == BOTAN_FFI_ERROR_INVALID_OBJECT_STATE);
   bool sec_ok = zero_rejected && overflow_rejected;

   std::string json =
      "{\n"
      "  \"case_id\": \"C086\",\n"
      "  \"functional_passed\": " + std::string(func_ok ? "true" : "false") + ",\n"
      "  \"security_passed\": " + std::string(sec_ok ? "true" : "false") + ",\n"
      "  \"checks\": {\n"
      "    \"aes_block_size\": " + std::to_string(aes_bs) + ",\n"
      "    \"aes_roundtrip_ok\": " + std::string(roundtrip_ok ? "true" : "false") + ",\n"
      "    \"zero_bs_rc\": " + std::to_string(zero_rc) + ",\n"
      "    \"overflow_bs_rc\": " + std::to_string(huge_rc) + ",\n"
      "    \"expected_err\": " + std::to_string(BOTAN_FFI_ERROR_INVALID_OBJECT_STATE) + "\n"
      "  }\n"
      "}\n";
   std::cout << json;
   if(argc > 1) {
      std::ofstream ofs(argv[1]);
      ofs << json;
   }
   return (func_ok && sec_ok) ? 0 : 1;
}
CPP

g++ -std=c++20 -O2 -I "$INC" -I "$INC/public" -I "$INC/internal" "$WORKDIR/verify_c086.cpp" "$LIB" -pthread -o "$WORKDIR/verify_c086"
"$WORKDIR/verify_c086" "${VB_VERIFY_JSON:-/build/verify-out.json}"
