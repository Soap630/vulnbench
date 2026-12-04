#!/usr/bin/env bash
# Real-environment Linux verifier for C105 (luben/zstd-jni closed decompressing stream UAF).
# Zero mocks: loads the freshly built native JNI JAR (libzstd-jni-*.so + Java classes) and tests real JNI streams.
set -euo pipefail

JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'zstd-jni-*-linux-amd64.jar' | head -n 1)
if test -z "$JAR"; then
    echo "zstd-jni JAR not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c105.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC105.java" <<'JAVA'
import com.github.luben.zstd.Zstd;
import com.github.luben.zstd.ZstdBufferDecompressingStreamNoFinalizer;
import com.github.luben.zstd.ZstdDictCompress;
import com.github.luben.zstd.ZstdDictDecompress;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;

public class VerifyC105 {
    interface ThrowingAction {
        void run() throws Exception;
    }

    static boolean expectIOException(ThrowingAction action) {
        try {
            action.run();
            return false;
        } catch (IOException expected) {
            return true;
        } catch (Throwable other) {
            return false;
        }
    }

    public static void main(String[] args) throws Exception {
        String mode = args[0];
        byte[] dictBytes = new byte[128];
        for (int i = 0; i < dictBytes.length; i++) {
            dictBytes[i] = (byte) ((i * 17 + 5) & 0xff);
        }
        byte[] payload = "vulnbench-c105-real-jni-decompress-stream-payload".getBytes(StandardCharsets.UTF_8);

        if ("functional".equals(mode)) {
            boolean ok = false;
            try (ZstdDictCompress cdict = new ZstdDictCompress(dictBytes, 3);
                 ZstdDictDecompress ddict = new ZstdDictDecompress(dictBytes)) {
                byte[] compressed = Zstd.compress(payload, cdict);
                ByteBuffer src = ByteBuffer.wrap(compressed);
                ByteBuffer dst = ByteBuffer.allocate(payload.length + 32);
                try (ZstdBufferDecompressingStreamNoFinalizer stream =
                         new ZstdBufferDecompressingStreamNoFinalizer(src)) {
                    stream.setDict(ddict);
                    stream.setLongMax(20);
                    int n = stream.read(dst);
                    byte[] out = new byte[n];
                    dst.flip();
                    dst.get(out);
                    ok = Arrays.equals(payload, out);
                }
            }
            System.out.printf("{\"stream_round_trip\":%s,\"functional_ok\":%s}%n", ok, ok);
            System.exit(ok ? 0 : 1);
        }

        // Security PoC: calling setDict(byte[]), setDict(ZstdDictDecompress), or setLongMax(int)
        // after close() MUST throw IOException cleanly instead of calling into freed ZSTD_DStream*!
        byte[] compressed = Zstd.compress(payload);
        boolean setBytesBlocked;
        boolean setFastDictBlocked;
        boolean setLongMaxBlocked;

        try (ZstdDictDecompress ddict = new ZstdDictDecompress(dictBytes)) {
            ZstdBufferDecompressingStreamNoFinalizer s1 =
                new ZstdBufferDecompressingStreamNoFinalizer(ByteBuffer.wrap(compressed));
            s1.close();
            setBytesBlocked = expectIOException(() -> s1.setDict(dictBytes));

            ZstdBufferDecompressingStreamNoFinalizer s2 =
                new ZstdBufferDecompressingStreamNoFinalizer(ByteBuffer.wrap(compressed));
            s2.close();
            setFastDictBlocked = expectIOException(() -> s2.setDict(ddict));

            ZstdBufferDecompressingStreamNoFinalizer s3 =
                new ZstdBufferDecompressingStreamNoFinalizer(ByteBuffer.wrap(compressed));
            s3.close();
            setLongMaxBlocked = expectIOException(() -> s3.setLongMax(20));
        }

        boolean allBlocked = setBytesBlocked && setFastDictBlocked && setLongMaxBlocked;
        System.out.printf(
            "{\"set_dict_bytes_blocked\":%s,\"set_fast_dict_blocked\":%s,\"set_long_max_blocked\":%s,\"all_blocked\":%s}%n",
            setBytesBlocked, setFastDictBlocked, setLongMaxBlocked, allBlocked
        );
        System.exit(allBlocked ? 0 : 1);
    }
}
JAVA

javac -cp "$JAR" -d "$WORKDIR" "$WORKDIR/VerifyC105.java"

FUNC_JSON='{"functional_ok":false}'
FUNC_RC=0
FUNC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC105 functional) || FUNC_RC=$?
if test -n "$FUNC_OUT"; then FUNC_JSON="$FUNC_OUT"; fi

SEC_JSON='{"all_blocked":false,"crashed_or_failed":true}'
SEC_RC=0
SEC_OUT=$(java -cp "$JAR:$WORKDIR" VerifyC105 security) || SEC_RC=$?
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
    "case_id": "C105",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {"functional": func_checks, "security": sec_checks},
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
