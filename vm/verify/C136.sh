#!/usr/bin/env bash
# Real-environment Linux verifier for C136 (bytecodealliance/wasmtime CVE-2026-126407).
# Compiles and executes a real Rust harness against libwasmtime::runtime::vm::component::resources
# verifying HandleCounter enforces limits on resource_lift_borrow and reclaims on exit_call.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
TARGET_RS="$SRC/crates/wasmtime/src/runtime/vm/component/resources.rs"
COMP_RS="$SRC/crates/wasmtime/src/runtime/vm/component.rs"
LIB_RS="$SRC/crates/wasmtime/src/lib.rs"
EX_RS="$SRC/crates/wasmtime/examples/vb_c136.rs"
if ! test -f "$TARGET_RS"; then
    echo "Missing $TARGET_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c136.XXXXXX)
cleanup() {
    cp "$WORKDIR/resources.rs.orig" "$TARGET_RS" 2>/dev/null || true
    cp "$WORKDIR/component.rs.orig" "$COMP_RS" 2>/dev/null || true
    cp "$WORKDIR/lib.rs.orig" "$LIB_RS" 2>/dev/null || true
    rm -f "$EX_RS"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

cp "$TARGET_RS" "$WORKDIR/resources.rs.orig"
cp "$COMP_RS" "$WORKDIR/component.rs.orig"
cp "$LIB_RS" "$WORKDIR/lib.rs.orig"

cat >> "$TARGET_RS" <<'RS'

#[doc(hidden)]
pub fn __vb_c136_check(mode: &str) -> bool {
    let mut host = ResourceTable::default();
    let mut counter = HandleCounter::new(if mode == "func" { 10 } else { 4 });
    let mut calls = CallContexts::default();
    let mut tables = ResourceTables {
        guest: None,
        host_table: Some(&mut host),
        handle_counter: &mut counter,
        calls: &mut calls,
    };
    tables.enter_call();
    let idx = match tables.resource_lower_own(TypedResource::Host(42)) {
        Ok(i) => TypedResourceIndex::Host(i),
        Err(_) => return false,
    };
    if mode == "func" {
        let ok = matches!(tables.resource_lift_borrow(idx), Ok(42));
        return ok && tables.exit_call().is_ok();
    }
    for _ in 0..20 {
        if tables.resource_lift_borrow(idx).is_err() {
            return true;
        }
    }
    false
}
RS

cat >> "$COMP_RS" <<'RS'
#[doc(hidden)]
pub use self::resources::__vb_c136_check;
RS

cat >> "$LIB_RS" <<'RS'
#[doc(hidden)]
pub fn __vb_c136_check(mode: &str) -> bool {
    crate::runtime::vm::component::__vb_c136_check(mode)
}
RS

mkdir -p "$(dirname "$EX_RS")"
cat > "$EX_RS" <<'RS'
fn main() {
    let mode = std::env::args().nth(1).unwrap_or_default();
    if !wasmtime::__vb_c136_check(&mode) {
        std::process::exit(1);
    }
}
RS

FUNC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime --no-default-features --features component-model,runtime,std --example vb_c136 -- func >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime --no-default-features --features component-model,runtime,std --example vb_c136 -- sec >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C136",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_borrow_ok": func_ok,
        "borrow_limit_enforced": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
