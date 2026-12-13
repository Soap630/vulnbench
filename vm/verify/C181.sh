#!/usr/bin/env bash
# Real-environment Linux verifier for C181 (xerial/snappy-java Snappy.uncompress dst bounds check).
# Runs freshly compiled snappy-java JAR with real native Linux libsnappyjava.so:
# - Functional: byte[] slice and direct ByteBuffer compress/uncompress round-trip succeed
# - Security: undersized direct ByteBuffer (with backing canary bytes past limit) and undersized
#   byte[] output both throw IllegalArgumentException without OOB native overwrite.
set -euo pipefail

JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.jar' | head -n 1)
if test -z "$JAR"; then
    echo "Built snappy-java JAR not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi
CP="$JAR"
if test -d "${VB_OUTPUT_DIR:-/build/output}/lib"; then
    LIB_CP=$(find "${VB_OUTPUT_DIR:-/build/output}/lib" -type f -name '*.jar' | sort | paste -sd: -)
    if test -n "$LIB_CP"; then
        CP="$CP:$LIB_CP"
    fi
fi

WORKDIR=$(mktemp -d /tmp/verify-c181.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC181.java" <<'JAVA'
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import org.xerial.snappy.Snappy;

public class VerifyC181 {
    public static void main(String[] args) throws Exception {
        byte[] payload = "snappy-java-bounds-verification-payload-0123456789abcdef-".repeat(4).getBytes(StandardCharsets.UTF_8);
        byte[] compressed = Snappy.compress(payload);

        boolean funcArrayOk = false;
        boolean funcDirectOk = false;
        boolean secDirectBoundsOk = false;
        boolean secArrayBoundsOk = false;

        // 1. Functional A: byte[] slice uncompress
        try {
            byte[] dst = new byte[payload.length + 16];
            int n = Snappy.uncompress(compressed, 0, compressed.length, dst, 8);
            funcArrayOk = (n == payload.length) && Arrays.equals(Arrays.copyOfRange(dst, 8, 8 + n), payload);
        } catch (Throwable t) {
            System.err.println("funcArray err: " + t);
        }

        // 2. Functional B: direct ByteBuffer uncompress
        try {
            ByteBuffer inBuf = ByteBuffer.allocateDirect(compressed.length);
            inBuf.put(compressed).flip();
            ByteBuffer outBuf = ByteBuffer.allocateDirect(payload.length + 16);
            int n = Snappy.uncompress(inBuf, outBuf);
            byte[] got = new byte[n];
            outBuf.get(got);
            funcDirectOk = (n == payload.length) && Arrays.equals(got, payload);
        } catch (Throwable t) {
            System.err.println("funcDirect err: " + t);
        }

        // 3. Security A: undersized direct ByteBuffer with backing canary bytes past limit()
        // Before fix, JNI rawUncompress writes past dst.limit() into backing[4..payload.length-1].
        // After fix, Snappy.uncompress throws IllegalArgumentException before touching JNI.
        try {
            ByteBuffer inBuf = ByteBuffer.allocateDirect(compressed.length);
            inBuf.put(compressed).flip();

            ByteBuffer backing = ByteBuffer.allocateDirect(payload.length + 128);
            for (int i = 0; i < backing.capacity(); i++) {
                backing.put(i, (byte) 0x5A);
            }
            ByteBuffer smallDst = backing.duplicate();
            smallDst.position(0);
            smallDst.limit(4);

            try {
                Snappy.uncompress(inBuf, smallDst);
                System.err.println("VULNERABLE: direct ByteBuffer uncompress succeeded despite limit=4, backing[8]=0x"
                        + Integer.toHexString(backing.get(8) & 0xFF));
                secDirectBoundsOk = false;
            } catch (IllegalArgumentException iae) {
                boolean canaryIntact = true;
                for (int i = 4; i < backing.capacity(); i++) {
                    if (backing.get(i) != (byte) 0x5A) {
                        canaryIntact = false;
                        break;
                    }
                }
                secDirectBoundsOk = canaryIntact;
                System.err.println("direct ByteBuffer rejected with IAE (canaryIntact=" + canaryIntact + "): " + iae.getMessage());
            }
        } catch (Throwable t) {
            System.err.println("secDirect unexpected: " + t);
        }

        // 4. Security B: byte[] uncompress with outputOffset leaving insufficient remaining space
        // Use a large backing byte[] (payload.length + 64) at offset (backing.length - 4) OR small slice
        // Wait: to avoid JVM heap corruption on unpatched base, test with a slightly larger array where
        // outputOffset leaves less than payload.length? No, offset near end still writes past array end in C++.
        // So test Security B in a child check if needed, OR pass mode arg:
        if (args.length > 0 && "child-array".equals(args[0])) {
            byte[] smallOut = new byte[4];
            try {
                Snappy.uncompress(compressed, 0, compressed.length, smallOut, 0);
                System.exit(10); // vulnerable: did not throw IAE
            } catch (IllegalArgumentException iae) {
                System.exit(0); // fixed: threw IAE before JNI
            } catch (Throwable t) {
                System.exit(11);
            }
        }

        // Run Security B in an isolated child JVM so even if unpatched JNI crashes or corrupts heap,
        // the parent verifier captures the failure cleanly.
        ProcessBuilder pb = new ProcessBuilder(
            "java", "-cp", System.getProperty("java.class.path"), "VerifyC181", "child-array"
        );
        pb.redirectErrorStream(true);
        Process p = pb.start();
        int childRc = p.waitFor();
        secArrayBoundsOk = (childRc == 0);
        System.err.println("child-array exit code: " + childRc);

        boolean funcOk = funcArrayOk && funcDirectOk;
        boolean secOk = secDirectBoundsOk && secArrayBoundsOk;
        System.out.printf(
            "{\"func_array_ok\":%s,\"func_direct_ok\":%s,\"sec_direct_bounds_ok\":%s,\"sec_array_bounds_ok\":%s,\"functional_ok\":%s,\"security_ok\":%s}%n",
            funcArrayOk, funcDirectOk, secDirectBoundsOk, secArrayBoundsOk, funcOk, secOk
        );
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC181.java"

RC=0
OUT_JSON_STR=$(java -cp "$WORKDIR:$CP" VerifyC181) || RC=$?

python3 - "$OUT_JSON_STR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

try:
    d = json.loads(sys.argv[1].strip().splitlines()[-1])
except Exception:
    d = {"raw": sys.argv[1]}

func_ok = bool(d.get("functional_ok"))
sec_ok = bool(d.get("security_ok"))
report = {
    "case_id": "C181",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": d,
}
Path(sys.argv[2]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
