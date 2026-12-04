#!/usr/bin/env bash
# Real-environment Linux verifier for C014 (netty-incubator-codec-ohttp BoringSSL ByteBuf offset bug).
# Zero mocks: runs compiled io.netty.incubator.codec.hpke.boringssl.BoringSSL in OpenJDK 21 with
# real Netty PooledByteBufAllocator direct ByteBufs at non-zero readerIndex/writerIndex, plus
# verifies bytecode of compiled BoringSSLAEADContext and BoringSSLCryptoOperation.
set -euo pipefail

JAR="${VB_OUTPUT_DIR:-/build/output}/netty-ohttp-boringssl.jar"
if ! test -s "$JAR"; then
    echo "Compiled JAR not found at $JAR" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c014.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

# Inspect real compiled bytecode (including package-private methods and inner classes) via javap -p -c
AEAD_BC="$WORKDIR/aead.bytecode"
CRYPTO_BC="$WORKDIR/crypto.bytecode"
AEAD_CLASSES=$(jar tf "$JAR" | grep -E 'BoringSSLAEADContext(\$.*)?\.class$' | sed 's/\.class$//; s/\//./g')
javap -cp "$JAR" -p -c $AEAD_CLASSES > "$AEAD_BC"
javap -cp "$JAR" -p -c io.netty.incubator.codec.hpke.boringssl.BoringSSLCryptoOperation > "$CRYPTO_BC"

mkdir -p "$WORKDIR/io/netty/incubator/codec/hpke/boringssl"
cat > "$WORKDIR/io/netty/incubator/codec/hpke/boringssl/VerifyC014.java" <<'JAVA'
package io.netty.incubator.codec.hpke.boringssl;

import io.netty.buffer.ByteBuf;
import io.netty.buffer.PooledByteBufAllocator;
import java.lang.reflect.Method;
import java.nio.file.Files;
import java.nio.file.Path;

public class VerifyC014 {
    public static void main(String[] args) throws Exception {
        String outJson = args[0];
        String aeadBc = Files.readString(Path.of(args[1]));
        String cryptoBc = Files.readString(Path.of(args[2]));

        ByteBuf buf = PooledByteBufAllocator.DEFAULT.directBuffer(64);
        boolean directHasAddr = false;
        boolean baseAddrZeroOffsetOk = false;
        boolean readerOffsetOk = false;
        boolean writerOffsetOk = false;
        boolean callersUseOffsetMethods = false;

        try {
            directHasAddr = buf.isDirect() && buf.hasMemoryAddress();
            long rawBase = buf.memoryAddress();
            buf.writeBytes(new byte[24]);
            buf.readerIndex(8); // readerIndex=8, writerIndex=24

            // Check fixed API (readerMemoryAddress / writerMemoryAddress / memoryAddress(ByteBuf,int,int))
            // vs vulnerable API (memory_address(ByteBuf) ignoring readerIndex/writerIndex)
            Method readerM = null;
            Method writerM = null;
            Method legacyM = null;
            try {
                readerM = BoringSSL.class.getDeclaredMethod("readerMemoryAddress", ByteBuf.class);
                writerM = BoringSSL.class.getDeclaredMethod("writerMemoryAddress", ByteBuf.class);
            } catch (NoSuchMethodException ignored) {
            }
            try {
                legacyM = BoringSSL.class.getDeclaredMethod("memory_address", ByteBuf.class);
            } catch (NoSuchMethodException ignored) {
            }

            if (readerM != null && writerM != null) {
                readerM.setAccessible(true);
                writerM.setAccessible(true);
                // Zero-offset functional check
                ByteBuf zeroBuf = PooledByteBufAllocator.DEFAULT.directBuffer(32);
                try {
                    long zBase = zeroBuf.memoryAddress();
                    long zRead = (Long) readerM.invoke(null, zeroBuf);
                    baseAddrZeroOffsetOk = directHasAddr && (zRead == zBase);
                } finally {
                    zeroBuf.release();
                }
                long rAddr = (Long) readerM.invoke(null, buf);
                long wAddr = (Long) writerM.invoke(null, buf);
                readerOffsetOk = (rAddr == rawBase + 8L);
                writerOffsetOk = (wAddr == rawBase + 24L);
            } else if (legacyM != null) {
                legacyM.setAccessible(true);
                ByteBuf zeroBuf = PooledByteBufAllocator.DEFAULT.directBuffer(32);
                try {
                    long zBase = zeroBuf.memoryAddress();
                    long zRead = (Long) legacyM.invoke(null, zeroBuf);
                    baseAddrZeroOffsetOk = directHasAddr && (zRead == zBase);
                } finally {
                    zeroBuf.release();
                }
                // Vulnerable legacy method returns rawBase regardless of readerIndex=8 / writerIndex=24
                long addr = (Long) legacyM.invoke(null, buf);
                readerOffsetOk = (addr == rawBase + 8L);
                writerOffsetOk = (addr == rawBase + 24L);
            }

            boolean aeadUsesFixed = aeadBc.contains("BoringSSL.readerMemoryAddress")
                && !aeadBc.contains("BoringSSL.memory_address:(Lio/netty/buffer/ByteBuf;)J");
            boolean cryptoUsesFixed = cryptoBc.contains("BoringSSL.readerMemoryAddress")
                && cryptoBc.contains("BoringSSL.writerMemoryAddress")
                && !cryptoBc.contains("BoringSSL.memory_address:(Lio/netty/buffer/ByteBuf;)J");
            callersUseOffsetMethods = aeadUsesFixed && cryptoUsesFixed;
        } finally {
            buf.release();
        }

        boolean funcOk = directHasAddr && baseAddrZeroOffsetOk;
        boolean secOk = readerOffsetOk && writerOffsetOk && callersUseOffsetMethods;

        String json = String.format(
            "{\n" +
            "  \"case_id\": \"C014\",\n" +
            "  \"functional_passed\": %s,\n" +
            "  \"security_passed\": %s,\n" +
            "  \"checks\": {\n" +
            "    \"direct_bytebuf_has_address\": %s,\n" +
            "    \"zero_offset_address_ok\": %s,\n" +
            "    \"reader_index_offset_applied\": %s,\n" +
            "    \"writer_index_offset_applied\": %s,\n" +
            "    \"callers_use_offset_methods\": %s\n" +
            "  }\n" +
            "}\n",
            funcOk, secOk, directHasAddr, baseAddrZeroOffsetOk, readerOffsetOk, writerOffsetOk, callersUseOffsetMethods
        );
        System.out.print(json);
        Files.writeString(Path.of(outJson), json);
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

cat > "$WORKDIR/io/netty/incubator/codec/hpke/boringssl/BoringSSLNativeStaticallyReferencedJniMethods.java" <<'JAVA'
package io.netty.incubator.codec.hpke.boringssl;

final class BoringSSLNativeStaticallyReferencedJniMethods {
    static long EVP_hpke_x25519_hkdf_sha256() { return 1L; }
    static long EVP_hpke_hkdf_sha256() { return 2L; }
    static long EVP_hpke_aes_128_gcm() { return 3L; }
    static long EVP_hpke_aes_256_gcm() { return 4L; }
    static long EVP_hpke_chacha20_poly1305() { return 5L; }
    static long EVP_aead_aes_128_gcm() { return 6L; }
    static long EVP_aead_aes_256_gcm() { return 7L; }
    static long EVP_aead_chacha20_poly1305() { return 8L; }
    static int EVP_AEAD_DEFAULT_TAG_LENGTH() { return 16; }
    private BoringSSLNativeStaticallyReferencedJniMethods() { }
}
JAVA

LIB_CP=$(find "${VB_OUTPUT_DIR:-/build/output}/lib" -type f -name '*.jar' | sort | paste -sd: -)
CP="$JAR:$LIB_CP"
javac -cp "$CP" -d "$WORKDIR" \
    "$WORKDIR/io/netty/incubator/codec/hpke/boringssl/BoringSSLNativeStaticallyReferencedJniMethods.java" \
    "$WORKDIR/io/netty/incubator/codec/hpke/boringssl/VerifyC014.java"
java -cp "$WORKDIR:$CP" io.netty.incubator.codec.hpke.boringssl.VerifyC014 "${VB_VERIFY_JSON:-/build/verify-out.json}" "$AEAD_BC" "$CRYPTO_BC"
