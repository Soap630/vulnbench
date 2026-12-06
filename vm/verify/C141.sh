#!/usr/bin/env bash
# Real-environment Linux verifier for C141 (gyscos/zstd-rs PR #384 InBuffer::pos OOB).
# Compiles and executes a real Rust test against zstd-safe linked with system libzstd 1.5.7 via pkg-config,
# verifying valid streaming compression round-trips while InBuffer.pos > src.len() panics safely before FFI.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
LIB_RS="$SRC/zstd-safe/src/lib.rs"
if ! test -f "$LIB_RS"; then
    echo "Missing $LIB_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0
export RUSTFLAGS="${RUSTFLAGS:-} -A dangerous_implicit_autorefs"

WORKDIR=$(mktemp -d /tmp/verify-c141.XXXXXX)
cleanup() {
    cp "$WORKDIR/lib.rs.orig" "$LIB_RS" 2>/dev/null || true
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

cp "$LIB_RS" "$WORKDIR/lib.rs.orig"

cat >> "$LIB_RS" <<'RS'

#[cfg(test)]
mod __vb_c141_tests {
    extern crate std;
    use std::vec;
    use super::*;

    #[test]
    fn vb_c141_functional_stream_roundtrip() {
        let mut cctx = CCtx::create();
        let input = b"hello zstd-safe streaming compression roundtrip check!";
        let mut out_vec = vec![0u8; 512];
        let mut in_buf = InBuffer::around(input);
        let mut out_buf = OutBuffer::around(&mut out_vec);
        let rem = cctx
            .compress_stream2(&mut out_buf, &mut in_buf, zstd_sys::ZSTD_EndDirective::ZSTD_e_end)
            .expect("compress_stream2 failed");
        assert_eq!(rem, 0);
        let compressed = out_buf.as_slice().to_vec();
        let mut restored = vec![0u8; input.len() + 16];
        let n = decompress(&mut restored[..], &compressed).expect("decompress failed");
        assert_eq!(&restored[..n], input);
    }

    #[test]
    fn vb_c141_security_inbuffer_pos_oob_panics() {
        // Call InBuffer::wrap() and forget the wrapper so we specifically verify that
        // InBuffer::wrap() itself rejects pos > src.len() BEFORE crossing the C FFI boundary
        // (rather than only panicking later in Drop::set_pos after C code already ran on OOB pos).
        let res = std::panic::catch_unwind(|| {
            let input = b"short";
            let mut in_buf = InBuffer::around(input);
            in_buf.pos = input.len() + 64;
            let wrapped = in_buf.wrap();
            std::mem::forget(wrapped);
        });
        assert!(
            res.is_err(),
            "expected InBuffer::wrap() to panic when InBuffer.pos > src.len() before crossing C FFI boundary"
        );
    }
}
RS

cd "$SRC"
FUNC_OK=false
if cargo test --offline --locked -p zstd-safe --features zstd-safe/pkg-config --lib vb_c141_functional_stream_roundtrip -- --nocapture > "$WORKDIR/func.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/func.log"; then
    FUNC_OK=true
fi
cat "$WORKDIR/func.log" >&2

SEC_OK=false
if cargo test --offline --locked -p zstd-safe --features zstd-safe/pkg-config --lib vb_c141_security_inbuffer_pos_oob_panics -- --nocapture > "$WORKDIR/sec.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec.log"; then
    SEC_OK=true
fi
cat "$WORKDIR/sec.log" >&2

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C141",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "stream_compress_roundtrip": func_ok,
        "inbuffer_pos_oob_panics_before_ffi": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
