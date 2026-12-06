#!/usr/bin/env bash
# Real-environment Linux verifier for C134 (xerial/snappy-java CVE-2026-116590).
# Loads the freshly compiled snappy-java JAR (with real Linux libsnappyjava.so JNI)
# and verifies normal Snappy compression/stream round-trip plus OOB/overflow range rejection.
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

WORKDIR=$(mktemp -d /tmp/verify-c134.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC134.java" <<'JAVA'
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import org.xerial.snappy.Snappy;
import org.xerial.snappy.SnappyError;
import org.xerial.snappy.SnappyInputStream;
import org.xerial.snappy.SnappyOutputStream;

public class VerifyC134 {
    static boolean throwsOn(Runnable r) {
        try {
            r.run();
            return false;
        } catch (IllegalArgumentException | IndexOutOfBoundsException | NullPointerException | SnappyError expected) {
            return true;
        } catch (Throwable other) {
            return false;
        }
    }

    public static void main(String[] args) throws Exception {
        String mode = args[0];
        if ("functional".equals(mode)) {
            byte[] payload = "vulnbench-c134-real-snappy-jni-roundtrip-payload".getBytes(StandardCharsets.UTF_8);
            byte[] comp = Snappy.compress(payload);
            byte[] decomp = Snappy.uncompress(comp);
            boolean rawOk = Arrays.equals(payload, decomp);

            ByteArrayOutputStream baos = new ByteArrayOutputStream();
            try (SnappyOutputStream sos = new SnappyOutputStream(baos)) {
                sos.write(payload, 0, payload.length);
            }
            byte[] readBack = new byte[payload.length];
            int total = 0;
            try (SnappyInputStream sis = new SnappyInputStream(new ByteArrayInputStream(baos.toByteArray()))) {
                int n;
                while (total < readBack.length && (n = sis.read(readBack, total, readBack.length - total)) != -1) {
                    total += n;
                }
            }
            boolean streamOk = total == payload.length && Arrays.equals(payload, readBack);
            boolean maxLenOk = Snappy.maxCompressedLength(1024) >= 1024;
            boolean ok = rawOk && streamOk && maxLenOk;
            System.out.printf("{\"raw_ok\":%s,\"stream_ok\":%s,\"max_len_ok\":%s,\"functional_ok\":%s}%n",
                rawOk, streamOk, maxLenOk, ok);
            System.exit(ok ? 0 : 1);
        }

        // Security checks: negative/overflow lengths & out-of-bounds array slices MUST throw cleanly in Java
        boolean maxNegBlocked = throwsOn(() -> Snappy.maxCompressedLength(-1));
        boolean maxOverflowBlocked = throwsOn(() -> Snappy.maxCompressedLength(Integer.MAX_VALUE));

        byte[] src = new byte[16];
        byte[] dst = new byte[16];
        boolean copyOobBlocked = throwsOn(() -> {
            try {
                Snappy.arrayCopy(src, 10, 100, dst, 0);
            } catch (RuntimeException e) {
                throw e;
            } catch (Exception e) {
                throw new RuntimeException(e);
            }
        });
        boolean copyIntOverflowBlocked = throwsOn(() -> {
            try {
                Snappy.arrayCopy(src, Integer.MAX_VALUE, 16, dst, 0);
            } catch (RuntimeException e) {
                throw e;
            } catch (Exception e) {
                throw new RuntimeException(e);
            }
        });

        ByteArrayOutputStream baos = new ByteArrayOutputStream();
        try (SnappyOutputStream sos = new SnappyOutputStream(baos)) {
            sos.write("hello".getBytes(StandardCharsets.UTF_8));
        }
        boolean writeOobBlocked = throwsOn(() -> {
            try (SnappyOutputStream sos = new SnappyOutputStream(new ByteArrayOutputStream())) {
                sos.write(src, -1, 4);
            } catch (RuntimeException e) {
                throw e;
            } catch (Exception e) {
                throw new RuntimeException(e);
            }
        });
        boolean readOobBlocked = throwsOn(() -> {
            try (SnappyInputStream sis = new SnappyInputStream(new ByteArrayInputStream(baos.toByteArray()))) {
                sis.read(dst, 12, 10);
            } catch (RuntimeException e) {
                throw e;
            } catch (Exception e) {
                throw new RuntimeException(e);
            }
        });

        boolean allBlocked = maxNegBlocked && maxOverflowBlocked && copyOobBlocked
            && copyIntOverflowBlocked && writeOobBlocked && readOobBlocked;
        System.out.printf(
            "{\"max_neg\":%s,\"max_overflow\":%s,\"copy_oob\":%s,\"copy_int_overflow\":%s,\"write_oob\":%s,\"read_oob\":%s,\"all_blocked\":%s}%n",
            maxNegBlocked, maxOverflowBlocked, copyOobBlocked, copyIntOverflowBlocked, writeOobBlocked, readOobBlocked, allBlocked
        );
        System.exit(allBlocked ? 0 : 1);
    }
}
JAVA

javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC134.java"

FUNC_JSON='{"functional_ok":false}'
FUNC_RC=0
FUNC_OUT=$(java -cp "$CP:$WORKDIR" VerifyC134 functional) || FUNC_RC=$?
if test -n "$FUNC_OUT"; then FUNC_JSON="$FUNC_OUT"; fi

SEC_JSON='{"all_blocked":false,"crashed_or_failed":true}'
SEC_RC=0
SEC_OUT=$(java -cp "$CP:$WORKDIR" VerifyC134 security) || SEC_RC=$?
if test -n "$SEC_OUT"; then SEC_JSON="$SEC_OUT"; fi

python3 - "${VB_VERIFY_JSON:-/build/verify-out.json}" "$FUNC_RC" "$FUNC_JSON" "$SEC_RC" "$SEC_JSON" <<'PY'
import json, sys
from pathlib import Path

out_json = Path(sys.argv[1])
func_rc = int(sys.argv[2])
sec_rc = int(sys.argv[4])
try:
    fc = json.loads(sys.argv[3])
except json.JSONDecodeError:
    fc = {"raw": sys.argv[3]}
try:
    sc = json.loads(sys.argv[5])
except json.JSONDecodeError:
    sc = {"raw": sys.argv[5]}

func_ok = func_rc == 0 and bool(fc.get("functional_ok"))
sec_ok = sec_rc == 0 and bool(sc.get("all_blocked"))
report = {
    "case_id": "C134",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {"functional": fc, "security": sc},
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
