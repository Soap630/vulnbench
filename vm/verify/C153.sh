#!/usr/bin/env bash
# Real-environment Linux verifier for C153 (luben/zstd-jni CVE-2026-87825 / GHSA-947w-pxjj-c7m9).
# Executes a real Java/JNI harness against the freshly compiled libzstd-jni.so + JAR verifying that
# ZstdCompressCtx and ZstdDecompressCtx hold a shared lock on loaded ZstdDictCompress/ZstdDictDecompress
# until reset()/close(), preventing premature dict.close() use-after-free of the native C dictionary.
set -euo pipefail

OUT="${VB_OUTPUT_DIR:-/build/output}"
JAR=$(find "$OUT" -maxdepth 1 -name 'zstd-jni-*.jar' | head -n 1)
if ! test -f "$JAR"; then
    echo "Compiled zstd-jni JAR not found under $OUT" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c153.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC153.java" <<'JAVA'
import com.github.luben.zstd.ZstdCompressCtx;
import com.github.luben.zstd.ZstdDecompressCtx;
import com.github.luben.zstd.ZstdDictCompress;
import com.github.luben.zstd.ZstdDictDecompress;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;

public class VerifyC153 {
    public static void main(String[] args) {
        byte[] dictBytes = ("common-prefix-dictionary-payload-for-zstd-jni-lifetime-verification-" +
            "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef").getBytes(StandardCharsets.UTF_8);
        byte[] plain = ("common-prefix-dictionary-payload-for-zstd-jni-lifetime-verification-" +
            "hello world from vulnbench C153!").getBytes(StandardCharsets.UTF_8);

        boolean funcOk = false;
        boolean cdictLockedWhileInUse = false;
        boolean ddictLockedWhileInUse = false;
        boolean releasedAfterCtxClose = false;

        // 1. Functional check: normal dictionary compress + decompress round-trip, then proper close order.
        try {
            ZstdDictCompress cdict = new ZstdDictCompress(dictBytes, 3);
            ZstdDictDecompress ddict = new ZstdDictDecompress(dictBytes);
            byte[] compressed;
            byte[] restored;
            try (ZstdCompressCtx cctx = new ZstdCompressCtx()) {
                cctx.loadDict(cdict);
                compressed = cctx.compress(plain);
            }
            try (ZstdDecompressCtx dctx = new ZstdDecompressCtx()) {
                dctx.loadDict(ddict);
                restored = dctx.decompress(compressed, plain.length);
            }
            cdict.close();
            ddict.close();
            funcOk = Arrays.equals(plain, restored);
        } catch (Throwable t) {
            System.err.println("Functional check error: " + t);
            t.printStackTrace(System.err);
        }

        // 2. Security check: premature dict.close() while ctx holds a reference to the native C dict
        // MUST be rejected with IllegalStateException instead of freeing native C memory (UAF).
        try {
            ZstdDictCompress cdict = new ZstdDictCompress(dictBytes, 3);
            ZstdCompressCtx cctx = new ZstdCompressCtx();
            cctx.loadDict(cdict);
            try {
                cdict.close();
                System.err.println("VULN: ZstdDictCompress.close() succeeded while still referenced by ZstdCompressCtx!");
            } catch (IllegalStateException expected) {
                cdictLockedWhileInUse = true;
            }
            cctx.close();
            // After cctx.close(), dict.close() must succeed cleanly without leaking the shared lock.
            cdict.close();

            ZstdDictDecompress ddict = new ZstdDictDecompress(dictBytes);
            ZstdDecompressCtx dctx = new ZstdDecompressCtx();
            dctx.loadDict(ddict);
            try {
                ddict.close();
                System.err.println("VULN: ZstdDictDecompress.close() succeeded while still referenced by ZstdDecompressCtx!");
            } catch (IllegalStateException expected) {
                ddictLockedWhileInUse = true;
            }
            dctx.close();
            ddict.close();
            releasedAfterCtxClose = true;
        } catch (Throwable t) {
            System.err.println("Security check unexpected error: " + t);
            t.printStackTrace(System.err);
        }

        boolean secOk = cdictLockedWhileInUse && ddictLockedWhileInUse && releasedAfterCtxClose;
        System.out.println("RESULT func=" + funcOk + " sec=" + secOk
            + " cdict_locked=" + cdictLockedWhileInUse
            + " ddict_locked=" + ddictLockedWhileInUse
            + " released_after_close=" + releasedAfterCtxClose);
    }
}
JAVA

javac -cp "$JAR" -d "$WORKDIR" "$WORKDIR/VerifyC153.java"
OUT_LINE=$(java -cp "$JAR:$WORKDIR" VerifyC153 | tee /dev/stderr | grep '^RESULT ' | tail -n 1 || true)

python3 - "$OUT_LINE" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, re, sys
from pathlib import Path

line = sys.argv[1]
def flag(name):
    m = re.search(rf"{name}=(true|false)", line)
    return bool(m and m.group(1) == "true")

func_ok = flag("func")
sec_ok = flag("sec")
report = {
    "case_id": "C153",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "dict_roundtrip_ok": func_ok,
        "cdict_locked_while_in_use": flag("cdict_locked"),
        "ddict_locked_while_in_use": flag("ddict_locked"),
        "released_after_ctx_close": flag("released_after_close"),
    },
}
Path(sys.argv[2]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
