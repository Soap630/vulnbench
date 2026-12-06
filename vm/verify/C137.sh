#!/usr/bin/env bash
# Real-environment Linux verifier for C137 (bytecodealliance/wasmtime CVE-2026-34941).
# Compiles and executes a real Rust harness against libwasmtime::runtime::component::values
# verifying push_flags safely ignores high undefined bits instead of panicking OOB.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
TARGET_RS="$SRC/crates/wasmtime/src/runtime/component/values.rs"
COMP_RS="$SRC/crates/wasmtime/src/runtime/component/mod.rs"
LIB_RS="$SRC/crates/wasmtime/src/lib.rs"
EX_RS="$SRC/crates/wasmtime/examples/vb_c137.rs"
if ! test -f "$TARGET_RS"; then
    echo "Missing $TARGET_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0
export RUSTFLAGS="${RUSTFLAGS:-} -A dangerous_implicit_autorefs"

WORKDIR=$(mktemp -d /tmp/verify-c137.XXXXXX)
cleanup() {
    cp "$WORKDIR/values.rs.orig" "$TARGET_RS" 2>/dev/null || true
    cp "$WORKDIR/component.rs.orig" "$COMP_RS" 2>/dev/null || true
    cp "$WORKDIR/lib.rs.orig" "$LIB_RS" 2>/dev/null || true
    rm -f "$EX_RS"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

cp "$TARGET_RS" "$WORKDIR/values.rs.orig"
cp "$COMP_RS" "$WORKDIR/component.rs.orig"
cp "$LIB_RS" "$WORKDIR/lib.rs.orig"

cat >> "$TARGET_RS" <<'RS'

#[doc(hidden)]
pub fn __vb_c137_check(mode: &str) -> bool {
    let ty = wasmtime_environ::component::TypeFlags {
        names: ["read".to_string(), "write".to_string()].into_iter().collect(),
        abi: wasmtime_environ::component::CanonicalAbiInfo::flags(2),
    };
    if mode == "func" {
        let mut out = Vec::new();
        push_flags(&ty, &mut out, 0, 0b11);
        let mut out2 = Vec::new();
        push_flags(&ty, &mut out2, 0, 0b10);
        return out == vec!["read".to_string(), "write".to_string()]
            && out2 == vec!["write".to_string()];
    }
    let outcome = std::panic::catch_unwind(|| {
        let mut out = Vec::new();
        push_flags(&ty, &mut out, 0, 0xFFFF_FFFF);
        out
    });
    match outcome {
        Ok(flags) => flags == vec!["read".to_string(), "write".to_string()],
        Err(_) => false,
    }
}
RS

cat >> "$COMP_RS" <<'RS'
#[doc(hidden)]
pub use self::values::__vb_c137_check;
RS

cat >> "$LIB_RS" <<'RS'
#[doc(hidden)]
pub fn __vb_c137_check(mode: &str) -> bool {
    crate::runtime::component::__vb_c137_check(mode)
}
RS

mkdir -p "$(dirname "$EX_RS")"
cat > "$EX_RS" <<'RS'
fn main() {
    let mode = std::env::args().nth(1).unwrap_or_default();
    if !wasmtime::__vb_c137_check(&mode) {
        std::process::exit(1);
    }
}
RS

FUNC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime --no-default-features --features component-model,runtime,std --example vb_c137 -- func >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime --no-default-features --features component-model,runtime,std --example vb_c137 -- sec >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C137",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "valid_flags_lifted_ok": func_ok,
        "high_bits_ignored_no_panic": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
