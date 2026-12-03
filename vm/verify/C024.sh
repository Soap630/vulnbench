#!/usr/bin/env bash
# Real-environment Linux verifier for C024 (luben/zstd-jni CVE-2026-90560).
# Zero mocks: loads the freshly built native JNI JAR (libzstd-jni-*.so + Java classes) and tests real JNI calls.
set -euo pipefail

JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'zstd-jni-*-linux-amd64.jar' | head -n 1)
if test -z "$JAR"; then
    echo "zstd-jni JAR not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c024.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC024.java" <<'JAVA'
import com.github.luben.zstd.Zstd;
import com.github.luben.zstd.ZstdDictCompress;
import com.github.luben.zstd.ZstdDictDecompress;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;

public class VerifyC024 {
    static boolean checkInvalidSlice(byte[] buf, int offset, int length) {
        try {
            ZstdDictDecompress dict = new ZstdDictDecompress(buf, offset, length);
            dict.close();
            return false;
        } catch (IllegalArgumentException | IndexOutOfBoundsException expected) {
            return true;
        } catch (Throwable other) {
            return false;
        }
    }

    public static void main(String[] args) throws Exception {
        String mode = args[0];
        if ("security".equals(mode)) {
            byte[] buf = new byte[16];
            boolean negOffset = checkInvalidSlice(buf, -1, 4);
            boolean negLength = checkInvalidSlice(buf, 0, -1);
            boolean overflow = checkInvalidSlice(buf, 4, 13);
            boolean pastEnd = checkInvalidSlice(buf, 17, 0);
            boolean overflowInt = checkInvalidSlice(buf, 1, Integer.MAX_VALUE);
            boolean allBlocked = negOffset && negLength && overflow && pastEnd && overflowInt;
            System.out.printf(
                "{\"neg_offset\":%s,\"neg_length\":%s,\"overflow\":%s,\"past_end\":%s,\"int_overflow\":%s,\"all_blocked\":%s}%n",
                negOffset, negLength, overflow, pastEnd, overflowInt, allBlocked
            );
            System.exit(allBlocked ? 0 : 1);
        }

        // Functional mode: real dictionary slice compression/decompression + trailing empty slice.
        byte[] backing = new byte[128];
        byte[] dictContent = "vulnbench-real-jni-dictionary-sample-0123456789abcdef".getBytes(StandardCharsets.UTF_8);
        System.arraycopy(dictContent, 0, backing, 16, dictContent.length);

        byte[] payload = "vulnbench-real-jni-dictionary-sample payload repeated payload repeated".getBytes(StandardCharsets.UTF_8);
        boolean roundTripOk = false;
        try (ZstdDictCompress cdict = new ZstdDictCompress(backing, 16, dictContent.length, 3);
             ZstdDictDecompress ddict = new ZstdDictDecompress(backing, 16, dictContent.length)) {
            byte[] compressed = Zstd.compress(payload, cdict);
            byte[] restored = Zstd.decompress(compressed, ddict, payload.length);
            roundTripOk = Arrays.equals(payload, restored);
        }

        boolean trailingEmptyOk = false;
        try (ZstdDictDecompress empty = new ZstdDictDecompress(backing, backing.length, 0)) {
            trailingEmptyOk = true;
        } catch (IllegalArgumentException | IndexOutOfBoundsException e) {
            trailingEmptyOk = false;
        } catch (IllegalStateException nativeEmpty) {
            // Native ZSTD_createDDict accepting or rejecting a 0-length slice is fine as long as
            // Java bounds check did not wrongly reject the valid trailing empty slice.
            trailingEmptyOk = true;
        }

        boolean funcOk = roundTripOk && trailingEmptyOk;
        System.out.printf(
            "{\"dict_round_trip\":%s,\"trailing_empty_slice\":%s,\"functional_ok\":%s}%n",
            roundTripOk, trailingEmptyOk, funcOk
        );
        System.exit(funcOk ? 0 : 1);
    }
}
JAVA

javac -cp "$JAR" -d "$WORKDIR" "$WORKDIR/VerifyC024.java"

FUNC_JSON='{"functional_ok":false}'
FUNC_RC=0
FUNC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC024 functional) || FUNC_RC=$?
if test -n "$FUNC_OUT"; then FUNC_JSON="$FUNC_OUT"; fi

SEC_JSON='{"all_blocked":false,"crashed_or_failed":true}'
SEC_RC=0
SEC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC024 security) || SEC_RC=$?
if test -n "$SEC_OUT"; then SEC_JSON="$SEC_OUT"; fi

python3 - "${VB_VERIFY_JSON:-/build/verify-out.json}" "$FUNC_RC" "$FUNC_JSON" "$SEC_RC" "$SEC_JSON" <<'PY'
import json
import sys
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
    "case_id": "C024",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "functional": func_checks,
        "security": sec_checks,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
