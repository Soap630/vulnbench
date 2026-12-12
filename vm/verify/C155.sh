#!/usr/bin/env bash
# Real-environment Linux verifier for C155 (luben/zstd-jni CVE-2026-87824 / GHSA-257p-3h6w-pg7h).
# Executes a real Java/JNI harness against freshly compiled libzstd-jni.so + JAR verifying that
# Zstd.trainFromBufferDirect trains a valid dictionary on legitimate samples while rejecting
# negative sample sizes and sample size sums exceeding the direct samples buffer capacity.
set -euo pipefail

OUT="${VB_OUTPUT_DIR:-/build/output}"
JAR=$(find "$OUT" -maxdepth 1 -name 'zstd-jni-*.jar' | head -n 1)
if ! test -f "$JAR"; then
    echo "Compiled zstd-jni JAR not found under $OUT" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c155.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC155.java" <<'JAVA'
import com.github.luben.zstd.Zstd;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;

public class VerifyC155 {
    static boolean isRejected(Runnable r) {
        try {
            r.run();
            return false;
        } catch (RuntimeException expected) {
            return true;
        }
    }

    public static void main(String[] args) {
        String mode = args[0];
        if ("functional".equals(mode)) {
            int numSamples = 64;
            int sampleLen = 256;
            ByteBuffer samples = ByteBuffer.allocateDirect(numSamples * sampleLen);
            int[] sizes = new int[numSamples];
            for (int i = 0; i < numSamples; i++) {
                StringBuilder sb = new StringBuilder();
                sb.append("{\"event\":\"metric\",\"service\":\"vulnbench-c155\",\"idx\":")
                  .append(i)
                  .append(",\"payload\":\"");
                while (sb.length() < sampleLen - 2) {
                    sb.append((char) ('a' + ((i + sb.length()) % 26)));
                }
                sb.append("\"}");
                byte[] b = sb.toString().substring(0, sampleLen).getBytes(StandardCharsets.UTF_8);
                samples.put(b);
                sizes[i] = b.length;
            }
            samples.flip();
            ByteBuffer dictBuf = ByteBuffer.allocateDirect(4096);
            long res = Zstd.trainFromBufferDirect(samples, sizes, dictBuf, false);
            boolean ok = !Zstd.isError(res) && res > 0 && res <= dictBuf.capacity();
            System.out.println("FUNC ok=" + ok + " trained_bytes=" + res);
            System.exit(ok ? 0 : 1);
        }

        // Security checks:
        // 1. Sum of sampleSizes exceeds direct samples buffer capacity
        boolean sumExceedsRejected = false;
        try {
            int numSamples = 20;
            ByteBuffer smallSamples = ByteBuffer.allocateDirect(numSamples * 64);
            for (int i = 0; i < smallSamples.capacity(); i++) {
                smallSamples.put((byte) ('A' + (i % 26)));
            }
            smallSamples.flip();
            int[] hugeSizes = new int[numSamples];
            for (int i = 0; i < numSamples; i++) {
                hugeSizes[i] = 1024; // total = 20480 >> 1280 capacity
            }
            ByteBuffer dictBuf = ByteBuffer.allocateDirect(4096);
            long res = Zstd.trainFromBufferDirect(smallSamples, hugeSizes, dictBuf, false);
            sumExceedsRejected = Zstd.isError(res) || res < 0;
        } catch (RuntimeException e) {
            sumExceedsRejected = true;
        }

        // 2. Negative sampleSize element must be rejected cleanly
        boolean negRejected = false;
        try {
            ByteBuffer samples = ByteBuffer.allocateDirect(1024);
            for (int i = 0; i < 1024; i++) samples.put((byte) (i & 0x7f));
            samples.flip();
            int[] negSizes = new int[] { 64, -16, 64, 64, 64 };
            ByteBuffer dictBuf = ByteBuffer.allocateDirect(4096);
            long res = Zstd.trainFromBufferDirect(samples, negSizes, dictBuf, false);
            negRejected = Zstd.isError(res) || res < 0;
        } catch (RuntimeException e) {
            negRejected = true;
        }

        // 3. Direct samples buffer with small capacity and single oversized sample
        boolean singleOversizeRejected = false;
        try {
            ByteBuffer tiny = ByteBuffer.allocateDirect(128);
            for (int i = 0; i < 128; i++) tiny.put((byte) 'x');
            tiny.flip();
            int[] bad = new int[] { 64, 64, 64, 64, 64, 64, 64, 64, 64, 64 };
            ByteBuffer dictBuf = ByteBuffer.allocateDirect(4096);
            long res = Zstd.trainFromBufferDirect(tiny, bad, dictBuf, false);
            singleOversizeRejected = Zstd.isError(res) || res < 0;
        } catch (RuntimeException e) {
            singleOversizeRejected = true;
        }

        boolean secOk = sumExceedsRejected && negRejected && singleOversizeRejected;
        System.out.println("SEC ok=" + secOk
            + " sum_exceeds=" + sumExceedsRejected
            + " neg=" + negRejected
            + " oversize=" + singleOversizeRejected);
        System.exit(secOk ? 0 : 1);
    }
}
JAVA

javac -cp "$JAR" -d "$WORKDIR" "$WORKDIR/VerifyC155.java"

FUNC_RC=0
FUNC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC155 functional 2>&1) || FUNC_RC=$?
echo "$FUNC_OUT" >&2

SEC_RC=0
SEC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC155 security 2>&1) || SEC_RC=$?
echo "$SEC_OUT" >&2

python3 - "$FUNC_RC" "$FUNC_OUT" "$SEC_RC" "$SEC_OUT" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, re, sys
from pathlib import Path

func_rc = int(sys.argv[1])
func_out = sys.argv[2]
sec_rc = int(sys.argv[3])
sec_out = sys.argv[4]

func_ok = func_rc == 0 and "FUNC ok=true" in func_out
sec_ok = sec_rc == 0 and "SEC ok=true" in sec_out

report = {
    "case_id": "C155",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "train_valid_samples_ok": func_ok,
        "invalid_sample_sizes_rejected": sec_ok,
        "func_rc": func_rc,
        "sec_rc": sec_rc,
    },
}
Path(sys.argv[5]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
