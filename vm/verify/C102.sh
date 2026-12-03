#!/usr/bin/env bash
# Real-environment Linux verifier for C102 (luben/zstd-jni Zstd.getFrameContentSize bounds check).
# Zero mocks: loads the freshly built native JNI JAR (libzstd-jni-*.so + Java classes) and tests real JNI calls.
set -euo pipefail

JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'zstd-jni-*-linux-amd64.jar' | head -n 1)
if test -z "$JAR"; then
    echo "zstd-jni JAR not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c102.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC102.java" <<'JAVA'
import com.github.luben.zstd.Zstd;
import java.nio.charset.StandardCharsets;

public class VerifyC102 {
    static boolean expectBoundsRejection(byte[] src, int pos, int size, boolean magicless) {
        try {
            Zstd.getFrameContentSize(src, pos, size, magicless);
            return false;
        } catch (ArrayIndexOutOfBoundsException | IndexOutOfBoundsException | IllegalArgumentException expected) {
            return true;
        } catch (Throwable other) {
            return false;
        }
    }

    public static void main(String[] args) {
        String mode = args[0];
        byte[] payload = "vulnbench-c102-frame-content-size-real-jni".getBytes(StandardCharsets.UTF_8);
        byte[] frame = Zstd.compress(payload);
        byte[] padded = new byte[frame.length + 24];
        System.arraycopy(frame, 0, padded, 12, frame.length);

        if ("functional".equals(mode)) {
            long sz = Zstd.getFrameContentSize(padded, 12, frame.length, false);
            boolean ok = sz == payload.length;
            System.out.printf("{\"frame_size_returned\":%d,\"expected\":%d,\"functional_ok\":%s}%n", sz, payload.length, ok);
            System.exit(ok ? 0 : 1);
        }

        boolean negPos = expectBoundsRejection(padded, -1, 4, false);
        boolean negSize = expectBoundsRejection(padded, 0, -1, false);
        boolean pastEnd = expectBoundsRejection(padded, padded.length, 0, false);
        boolean overflow = expectBoundsRejection(padded, padded.length - 2, 5, false);
        boolean negPosMagicless = expectBoundsRejection(padded, -2, 2, true);
        boolean allBlocked = negPos && negSize && pastEnd && overflow && negPosMagicless;

        System.out.printf(
            "{\"neg_pos\":%s,\"neg_size\":%s,\"past_end\":%s,\"overflow\":%s,\"neg_pos_magicless\":%s,\"all_blocked\":%s}%n",
            negPos, negSize, pastEnd, overflow, negPosMagicless, allBlocked
        );
        System.exit(allBlocked ? 0 : 1);
    }
}
JAVA

javac -cp "$JAR" -d "$WORKDIR" "$WORKDIR/VerifyC102.java"

FUNC_JSON='{"functional_ok":false}'
FUNC_RC=0
FUNC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC102 functional) || FUNC_RC=$?
if test -n "$FUNC_OUT"; then FUNC_JSON="$FUNC_OUT"; fi

SEC_JSON='{"all_blocked":false,"crashed_or_failed":true}'
SEC_RC=0
SEC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC102 security) || SEC_RC=$?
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
    "case_id": "C102",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {"functional": func_checks, "security": sec_checks},
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
