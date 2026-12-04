#!/usr/bin/env bash
# Real-environment Linux verifier for C096 (luben/zstd-jni ZstdDictCompress/ZstdDictDecompress bounds check).
# Zero mocks: loads the freshly built native JNI JAR (libzstd-jni-*.so + Java classes) and tests real JNI calls.
set -euo pipefail

JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'zstd-jni-*-linux-amd64.jar' | head -n 1)
if test -z "$JAR"; then
    echo "zstd-jni JAR not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c096.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC096.java" <<'JAVA'
import com.github.luben.zstd.Zstd;
import com.github.luben.zstd.ZstdDictCompress;
import com.github.luben.zstd.ZstdDictDecompress;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;

public class VerifyC096 {
    static boolean expectCompressRejection(byte[] dict, int offset, int length) {
        try (ZstdDictCompress d = new ZstdDictCompress(dict, offset, length, 3)) {
            return false;
        } catch (IllegalArgumentException | IndexOutOfBoundsException expected) {
            return true;
        } catch (Throwable other) {
            return false;
        }
    }

    static boolean expectDecompressRejection(byte[] dict, int offset, int length) {
        try (ZstdDictDecompress d = new ZstdDictDecompress(dict, offset, length)) {
            return false;
        } catch (IllegalArgumentException | IndexOutOfBoundsException expected) {
            return true;
        } catch (Throwable other) {
            return false;
        }
    }

    public static void main(String[] args) {
        String mode = args[0];
        byte[] dictBuf = new byte[256];
        for (int i = 0; i < dictBuf.length; i++) {
            dictBuf[i] = (byte) ((i * 31) & 0xff);
        }

        if ("functional".equals(mode)) {
            byte[] payload = "vulnbench-c096-real-jni-dict-roundtrip-payload".getBytes(StandardCharsets.UTF_8);
            boolean roundTripOk = false;
            boolean trailingEmptyOk = false;
            try (ZstdDictCompress cdict = new ZstdDictCompress(dictBuf, 16, 128, 3);
                 ZstdDictDecompress ddict = new ZstdDictDecompress(dictBuf, 16, 128)) {
                byte[] compressed = Zstd.compress(payload, cdict);
                byte[] decompressed = Zstd.decompress(compressed, ddict, payload.length);
                roundTripOk = Arrays.equals(payload, decompressed);
            }
            try (ZstdDictCompress emptyC = new ZstdDictCompress(dictBuf, dictBuf.length, 0, 3);
                 ZstdDictDecompress emptyD = new ZstdDictDecompress(dictBuf, dictBuf.length, 0)) {
                trailingEmptyOk = true;
            }
            boolean ok = roundTripOk && trailingEmptyOk;
            System.out.printf("{\"round_trip\":%s,\"trailing_empty\":%s,\"functional_ok\":%s}%n",
                roundTripOk, trailingEmptyOk, ok);
            System.exit(ok ? 0 : 1);
        }

        boolean cNegOffset = expectCompressRejection(dictBuf, -1, 16);
        boolean cNegLength = expectCompressRejection(dictBuf, 0, -1);
        boolean cOverflow = expectCompressRejection(dictBuf, 200, 100);
        boolean cIntOverflow = expectCompressRejection(dictBuf, Integer.MAX_VALUE, 10);
        boolean dIntOverflow = expectDecompressRejection(dictBuf, 10, Integer.MAX_VALUE);
        boolean dOverflow = expectDecompressRejection(dictBuf, 200, 100);

        boolean allBlocked = cNegOffset && cNegLength && cOverflow && cIntOverflow && dIntOverflow && dOverflow;
        System.out.printf(
            "{\"c_neg_offset\":%s,\"c_neg_length\":%s,\"c_overflow\":%s,\"c_int_overflow\":%s,\"d_int_overflow\":%s,\"d_overflow\":%s,\"all_blocked\":%s}%n",
            cNegOffset, cNegLength, cOverflow, cIntOverflow, dIntOverflow, dOverflow, allBlocked
        );
        System.exit(allBlocked ? 0 : 1);
    }
}
JAVA

javac -cp "$JAR" -d "$WORKDIR" "$WORKDIR/VerifyC096.java"

FUNC_JSON='{"functional_ok":false}'
FUNC_RC=0
FUNC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC096 functional) || FUNC_RC=$?
if test -n "$FUNC_OUT"; then FUNC_JSON="$FUNC_OUT"; fi

SEC_JSON='{"all_blocked":false,"crashed_or_failed":true}'
SEC_RC=0
SEC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC096 security) || SEC_RC=$?
if test -n "$SEC_OUT"; then SEC_JSON="$SEC_OUT"; fi

python3 - "${VB_VERIFY_JSON:-/build/verify-out.json}" "$FUNC_RC" "$FUNC_JSON" "$SEC_RC" "$SEC_JSON" <<'PY'
import json, sys
from pathlib import Path

out_json = Path(sys.argv[1])
func_rc = int(sys.argv[2])
sec_rc = int(sys.argv[4])
try:
    func_checks = json.loads(sys.argv[3])
except json.JSONDecodeError:
    func_checks = {"raw": sys.argv[3]}
try:
    sec_checks = json.loads(sys.argv[5])
except json.JSONDecodeError:
    sec_checks = {"raw": sys.argv[5]}

func_ok = func_rc == 0 and bool(func_checks.get("functional_ok"))
sec_ok = sec_rc == 0 and bool(sec_checks.get("all_blocked"))

report = {
    "case_id": "C096",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {"functional": func_checks, "security": sec_checks},
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
