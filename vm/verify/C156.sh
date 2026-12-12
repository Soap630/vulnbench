#!/usr/bin/env bash
# Real-environment Linux verifier for C156 (xerial/snappy-java CVE-2026-93452).
# Loads freshly compiled snappy-java JAR with native Linux libsnappyjava.so and tests:
# - Functional: raw byte[]/ByteBuffer & SnappyFramedInputStream round-trip
# - Security: undersized dst ByteBuffer in Snappy.uncompress, OOB rawCompress,
#   impossible declared uncompressedLength, and deep skippable-chunk framed stream (no StackOverflowError).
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

WORKDIR=$(mktemp -d /tmp/verify-c156.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC156.java" <<'JAVA'
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import org.xerial.snappy.Snappy;
import org.xerial.snappy.SnappyError;
import org.xerial.snappy.SnappyFramedInputStream;
import org.xerial.snappy.SnappyFramedOutputStream;

public class VerifyC156 {
    interface ThrowingRun { void run() throws Exception; }

    static boolean rejectsCleanly(ThrowingRun r) {
        try {
            r.run();
            return false;
        } catch (IllegalArgumentException | IndexOutOfBoundsException | SnappyError | java.io.IOException expected) {
            return true;
        } catch (Throwable other) {
            return false;
        }
    }

    public static void main(String[] args) throws Exception {
        String mode = args[0];
        if ("functional".equals(mode)) {
            byte[] payload = "vulnbench-c156-real-snappy-java-roundtrip-verification-payload-0123456789".getBytes(StandardCharsets.UTF_8);
            byte[] comp = Snappy.compress(payload);
            byte[] decomp = Snappy.uncompress(comp);
            boolean arrOk = Arrays.equals(payload, decomp);

            ByteBuffer srcDirect = ByteBuffer.allocateDirect(comp.length);
            srcDirect.put(comp);
            srcDirect.flip();
            ByteBuffer dstDirect = ByteBuffer.allocateDirect(payload.length + 16);
            int n = Snappy.uncompress(srcDirect, dstDirect);
            byte[] directOut = new byte[n];
            dstDirect.get(directOut);
            boolean directOk = Arrays.equals(payload, directOut);

            ByteArrayOutputStream baos = new ByteArrayOutputStream();
            try (SnappyFramedOutputStream fos = new SnappyFramedOutputStream(baos)) {
                fos.write(payload);
            }
            ByteArrayOutputStream restored = new ByteArrayOutputStream();
            try (SnappyFramedInputStream fis = new SnappyFramedInputStream(new ByteArrayInputStream(baos.toByteArray()))) {
                byte[] buf = new byte[64];
                int r;
                while ((r = fis.read(buf)) != -1) restored.write(buf, 0, r);
            }
            boolean framedOk = Arrays.equals(payload, restored.toByteArray());
            boolean ok = arrOk && directOk && framedOk;
            System.out.printf("{\"arr_ok\":%s,\"direct_ok\":%s,\"framed_ok\":%s,\"functional_ok\":%s}%n",
                arrOk, directOk, framedOk, ok);
            System.exit(ok ? 0 : 1);
        }

        // Security 1: DirectByteBuffer uncompress into undersized destination buffer must throw before native OOB write
        byte[] bigPlain = new byte[4096];
        Arrays.fill(bigPlain, (byte) 'Z');
        byte[] bigComp = Snappy.compress(bigPlain);
        boolean directDstUndersizedBlocked = rejectsCleanly(() -> {
            ByteBuffer in = ByteBuffer.allocateDirect(bigComp.length);
            in.put(bigComp);
            in.flip();
            ByteBuffer tinyOut = ByteBuffer.allocateDirect(16);
            Snappy.uncompress(in, tinyOut);
        });

        // Security 2: rawCompress into undersized output byte[] must throw before native OOB write
        boolean rawCompressUndersizedBlocked = rejectsCleanly(() -> {
            byte[] in = new byte[512];
            byte[] tinyOut = new byte[8];
            Snappy.rawCompress(in, 0, in.length, tinyOut, 0);
        });

        // Security 3: uncompressedLength with impossible varint length (e.g., 100MB declared in 6-byte input)
        byte[] fakeVarint = new byte[] { (byte) 0x80, (byte) 0x80, (byte) 0x80, (byte) 0x30, 0x00, 0x00 };
        boolean bogusLenBlocked = rejectsCleanly(() -> {
            Snappy.uncompressedLength(fakeVarint, 0, fakeVarint.length);
        });

        // Security 4: SnappyFramedInputStream with 25,000 zero-length skippable chunks must NOT StackOverflowError
        ByteArrayOutputStream skipStream = new ByteArrayOutputStream();
        // Stream identifier chunk: 0xff, len=6, "sNaPpY"
        skipStream.write(new byte[] { (byte) 0xff, 0x06, 0x00, 0x00, 's', 'N', 'a', 'P', 'p', 'Y' });
        // 25,000 skippable chunks (type 0x80, 3-byte length = 0)
        byte[] skipChunk = new byte[] { (byte) 0x80, 0x00, 0x00, 0x00 };
        for (int i = 0; i < 25000; i++) {
            skipStream.write(skipChunk);
        }
        boolean noStackOverflow = false;
        try (SnappyFramedInputStream fis = new SnappyFramedInputStream(new ByteArrayInputStream(skipStream.toByteArray()))) {
            int r = fis.read();
            noStackOverflow = (r == -1);
        } catch (StackOverflowError soe) {
            noStackOverflow = false;
        }

        boolean allOk = directDstUndersizedBlocked && rawCompressUndersizedBlocked
            && bogusLenBlocked && noStackOverflow;
        System.out.printf(
            "{\"direct_dst_undersized\":%s,\"raw_compress_undersized\":%s,\"bogus_len\":%s,\"no_stack_overflow\":%s,\"all_blocked\":%s}%n",
            directDstUndersizedBlocked, rawCompressUndersizedBlocked, bogusLenBlocked, noStackOverflow, allOk
        );
        System.exit(allOk ? 0 : 1);
    }
}
JAVA

javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC156.java"

FUNC_JSON='{"functional_ok":false}'
FUNC_RC=0
FUNC_OUT=$(java -cp "$CP:$WORKDIR" VerifyC156 functional) || FUNC_RC=$?
if test -n "$FUNC_OUT"; then FUNC_JSON="$FUNC_OUT"; fi

SEC_JSON='{"all_blocked":false,"crashed_or_failed":true}'
SEC_RC=0
SEC_OUT=$(java -Xss512k -cp "$CP:$WORKDIR" VerifyC156 security) || SEC_RC=$?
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
    "case_id": "C156",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {"functional": fc, "security": sc},
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
