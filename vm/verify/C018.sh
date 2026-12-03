#!/usr/bin/env bash
# Real-environment Linux verifier for C018 (yawkat/lz4-java StreamingXXHash32JNI/64JNI bounds checks).
# Zero mocks: loads the freshly compiled lz4-java JAR (with real JNI native library) and verifies
# valid hashing, trailing empty slices, and invalid-slice rejection on SafeUtils, ByteBufferUtils,
# and StreamingXXHash32/64 JNI instances.
set -euo pipefail

JAVA_BIN=java
JAVAC_BIN=javac
if test -x /build/jdk/bin/java; then
    JAVA_BIN=/build/jdk/bin/java
    JAVAC_BIN=/build/jdk/bin/javac
fi

LZ4_JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -type f -name 'lz4-java-*.jar' ! -name '*-sources.jar' ! -name '*-javadoc.jar' | head -n 1)
if test -z "$LZ4_JAR"; then
    echo "lz4-java JAR not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c018.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC018.java" <<'JAVA'
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import net.jpountz.util.ByteBufferUtils;
import net.jpountz.util.SafeUtils;
import net.jpountz.xxhash.StreamingXXHash32;
import net.jpountz.xxhash.StreamingXXHash64;
import net.jpountz.xxhash.XXHashFactory;

public class VerifyC018 {
    static boolean expectBoundsRejection(Runnable r) {
        try {
            r.run();
            return false;
        } catch (ArrayIndexOutOfBoundsException | IndexOutOfBoundsException | IllegalArgumentException expected) {
            return true;
        } catch (Throwable other) {
            return false;
        }
    }

    public static void main(String[] args) {
        String mode = args[0];
        XXHashFactory factory = XXHashFactory.nativeInstance();
        byte[] data = "vulnbench-lz4-real-jni-test-data".getBytes(StandardCharsets.UTF_8);

        if ("functional".equals(mode)) {
            boolean ok = true;
            try (StreamingXXHash32 h32 = factory.newStreamingHash32(0);
                 StreamingXXHash64 h64 = factory.newStreamingHash64(0L)) {
                h32.update(data, 0, data.length);
                h32.update(data, data.length, 0); // valid trailing empty slice
                int v32 = h32.getValue();

                h64.update(data, 0, data.length);
                h64.update(data, data.length, 0); // valid trailing empty slice
                long v64 = h64.getValue();

                int oneShot32 = factory.hash32().hash(data, 0, data.length, 0);
                long oneShot64 = factory.hash64().hash(data, 0, data.length, 0L);

                SafeUtils.checkRange(data, data.length, 0);
                ByteBuffer bb = ByteBuffer.wrap(data);
                ByteBufferUtils.checkRange(bb, bb.capacity(), 0);

                ok = (v32 == oneShot32) && (v64 == oneShot64);
            } catch (Throwable t) {
                t.printStackTrace(System.err);
                ok = false;
            }
            System.out.printf("{\"functional_ok\":%s}%n", ok);
            System.exit(ok ? 0 : 1);
        }

        // Security mode: reject negative/out-of-bounds slices including len==0 at invalid offset
        byte[] buf = new byte[8];
        ByteBuffer bb = ByteBuffer.wrap(buf);

        boolean safeNegOffZeroLen = expectBoundsRejection(() -> SafeUtils.checkRange(buf, -1, 0));
        boolean safePastEndZeroLen = expectBoundsRejection(() -> SafeUtils.checkRange(buf, 9, 0));
        boolean bbNegOffZeroLen = expectBoundsRejection(() -> ByteBufferUtils.checkRange(bb, -1, 0));
        boolean bbPastEndZeroLen = expectBoundsRejection(() -> ByteBufferUtils.checkRange(bb, 9, 0));

        boolean h32Blocked = false;
        boolean h64Blocked = false;
        try (StreamingXXHash32 h32 = factory.newStreamingHash32(0);
             StreamingXXHash64 h64 = factory.newStreamingHash64(0L)) {
            h32Blocked =
                expectBoundsRejection(() -> h32.update(buf, -1, 4))
                && expectBoundsRejection(() -> h32.update(buf, 4, 10))
                && expectBoundsRejection(() -> h32.update(buf, 9, 0))
                && expectBoundsRejection(() -> h32.update(buf, 0, -1));
            h64Blocked =
                expectBoundsRejection(() -> h64.update(buf, -1, 4))
                && expectBoundsRejection(() -> h64.update(buf, 4, 10))
                && expectBoundsRejection(() -> h64.update(buf, 9, 0))
                && expectBoundsRejection(() -> h64.update(buf, 0, -1));
        }

        boolean allOk = safeNegOffZeroLen && safePastEndZeroLen && bbNegOffZeroLen && bbPastEndZeroLen && h32Blocked && h64Blocked;
        System.out.printf(
            "{\"safe_utils_zero_len\":%s,\"bytebuffer_utils_zero_len\":%s,\"streaming_xxhash32_jni\":%s,\"streaming_xxhash64_jni\":%s,\"all_blocked\":%s}%n",
            safeNegOffZeroLen && safePastEndZeroLen,
            bbNegOffZeroLen && bbPastEndZeroLen,
            h32Blocked,
            h64Blocked,
            allOk
        );
        System.exit(allOk ? 0 : 1);
    }
}
JAVA

"$JAVAC_BIN" -cp "$LZ4_JAR" -d "$WORKDIR" "$WORKDIR/VerifyC018.java"

FUNC_JSON='{"functional_ok":false}'
FUNC_RC=0
FUNC_OUT=$("$JAVA_BIN" -cp "$LZ4_JAR:$WORKDIR" VerifyC018 functional) || FUNC_RC=$?
if test -n "$FUNC_OUT"; then FUNC_JSON="$FUNC_OUT"; fi

SEC_JSON='{"all_blocked":false,"crashed_or_failed":true}'
SEC_RC=0
SEC_OUT=$("$JAVA_BIN" -cp "$LZ4_JAR:$WORKDIR" VerifyC018 security) || SEC_RC=$?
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
    "case_id": "C018",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {"functional": func_checks, "security": sec_checks},
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
