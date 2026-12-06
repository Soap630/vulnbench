#!/usr/bin/env bash
# Real-environment Linux verifier for C140 (luben/zstd-jni CVE-2026-87823).
# Loads the freshly compiled native JNI JAR and exercises real DirectByteBuffer calls
# with both valid payloads and 32-bit signed integer overflow offsets/sizes.
set -euo pipefail

JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'zstd-jni-*-linux-amd64.jar' | head -n 1)
if test -z "$JAR"; then
    echo "zstd-jni JAR not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c140.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC140.java" <<'JAVA'
import com.github.luben.zstd.Zstd;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;

public class VerifyC140 {
    public static void main(String[] args) {
        String mode = args[0];
        byte[] plain = "vulnbench-zstd-jni-direct-byte-buffer-c140-payload-0123456789".getBytes(StandardCharsets.UTF_8);
        byte[] compressed = Zstd.compress(plain);

        // Build a direct ByteBuffer containing the valid compressed frame at offset 0
        ByteBuffer direct = ByteBuffer.allocateDirect(compressed.length + 16);
        direct.put(compressed);
        direct.flip();

        if ("functional".equals(mode)) {
            long frameSize = Zstd.findDirectByteBufferFrameCompressedSize(direct, 0, compressed.length);
            long decompSize = Zstd.decompressedDirectByteBufferSize(direct, 0, compressed.length);
            long contentSize = Zstd.getDirectByteBufferFrameContentSize(direct, 0, compressed.length, false);
            boolean ok = (frameSize == compressed.length)
                && (decompSize == plain.length)
                && (contentSize == plain.length);
            System.out.printf(
                "{\"frame_size\":%d,\"decomp_size\":%d,\"content_size\":%d,\"functional_ok\":%s}%n",
                frameSize, decompSize, contentSize, ok
            );
            System.exit(ok ? 0 : 1);
        }

        // Security: 32-bit int overflow in jni_zstd.c:
        // Case A: decompressedDirectByteBufferSize / getDirectByteBufferFrameContentSize
        //   (jsize) src_offset + (jsize) src_size > src_cap
        //   With src_offset = 0, we don't overflow, so use src_offset = 1 and src_size = Integer.MAX_VALUE:
        //   In 32-bit signed C: (int)1 + (int)2147483647 == -2147483648 <= src_cap (BYPASS on base!)
        //   Wait: to avoid segfaulting on base if it reads at offset 1, use a valid compressed frame at offset 0
        //   with src_offset = 0? No, 0 + INT_MAX = INT_MAX > src_cap.
        //   Use src_offset = 4 (inside buffer!), wait: put compressed frame at offset 4 inside direct buffer!
        ByteBuffer safeDirect = ByteBuffer.allocateDirect(compressed.length + 64);
        safeDirect.position(4);
        safeDirect.put(compressed);
        safeDirect.rewind();

        // With src_offset = 4, src_size = Integer.MAX_VALUE:
        //   Base (32-bit): 4 + 2147483647 wraps to -2147483645 <= cap -> bypasses check and reads valid frame at ptr+4 -> returns plain.length!
        //   Fixed (64-bit): 4L + 2147483647L > cap -> returns -ZSTD_error_GENERIC (Zstd.isError == true)!
        long r1 = Zstd.decompressedDirectByteBufferSize(safeDirect, 4, Integer.MAX_VALUE);
        long r2 = Zstd.getDirectByteBufferFrameContentSize(safeDirect, 4, Integer.MAX_VALUE, false);
        // For findDirectByteBufferFrameCompressedSize:
        //   (jsize) src_offset > src_cap - (jsize) src_size
        //   With src_cap = compressed.length + 64 (say 120), src_offset = 4, src_size = Integer.MAX_VALUE:
        //   On base: src_cap - src_size = 120 - 2147483647 = -2147483527; 4 > -2147483527 is true (so rejected).
        //   To trigger underflow in `src_cap - src_size`: pick src_cap small? No, src_cap >= 0 and src_size >= 0 so
        //   src_cap - src_size is in [-INT_MAX, INT_MAX] and never wraps under 32-bit!
        //   Wait: `src_offset > src_cap - src_size` DOES NOT overflow for positive values, whereas
        //   `src_offset + src_size > src_cap` DOES overflow for src_offset=4, src_size=Integer.MAX_VALUE!
        boolean decompBlocked = Zstd.isError(r1) && r1 != plain.length;
        boolean contentBlocked = Zstd.isError(r2) && r2 != plain.length;
        boolean allBlocked = decompBlocked && contentBlocked;
        System.out.printf(
            "{\"r1\":%d,\"r2\":%d,\"decomp_blocked\":%s,\"content_blocked\":%s,\"all_blocked\":%s}%n",
            r1, r2, decompBlocked, contentBlocked, allBlocked
        );
        System.exit(allBlocked ? 0 : 1);
    }
}
JAVA

javac -cp "$JAR" -d "$WORKDIR" "$WORKDIR/VerifyC140.java"

FUNC_JSON='{"functional_ok":false}'
FUNC_RC=0
FUNC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC140 functional) || FUNC_RC=$?
if test -n "$FUNC_OUT"; then FUNC_JSON="$FUNC_OUT"; fi

SEC_JSON='{"all_blocked":false}'
SEC_RC=0
SEC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC140 security) || SEC_RC=$?
if test -n "$SEC_OUT"; then SEC_JSON="$SEC_OUT"; fi

python3 - "${VB_VERIFY_JSON:-/build/verify-out.json}" "$FUNC_RC" "$FUNC_JSON" "$SEC_RC" "$SEC_JSON" <<'PY'
import json, sys
from pathlib import Path
out_json = Path(sys.argv[1])
func_rc = int(sys.argv[2])
sec_rc = int(sys.argv[4])
func_checks = json.loads(sys.argv[3]) if sys.argv[3].strip().startswith("{") else {"raw": sys.argv[3]}
sec_checks = json.loads(sys.argv[5]) if sys.argv[5].strip().startswith("{") else {"raw": sys.argv[5]}
func_ok = func_rc == 0 and bool(func_checks.get("functional_ok"))
sec_ok = sec_rc == 0 and bool(sec_checks.get("all_blocked"))
report = {
    "case_id": "C140",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {"functional": func_checks, "security": sec_checks},
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
