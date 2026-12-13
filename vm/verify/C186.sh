#!/usr/bin/env bash
# Real-environment Linux verifier for C186 (Wasmtime WASI preview 0 poll_oneoff fuel bypass).
# Uses dedicated integration test `--test vb_c186` against compiled `wasmtime-wasi` (p0,p1):
# - Functional: p0 `WasiUnstable::poll_oneoff` with 1 valid clock subscription and sufficient fuel succeeds
# - Security: p0 `WasiUnstable::poll_oneoff` with hostcall_fuel=16 and 64 subscriptions fails with fuel trap.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
WASI_TOML="$SRC/crates/wasi/Cargo.toml"
P0_RS="$SRC/crates/wasi/src/p0.rs"
TEST_FILE="$SRC/crates/wasi/tests/vb_c186.rs"
if ! test -f "$WASI_TOML" || ! test -f "$P0_RS"; then
    echo "Missing wasmtime-wasi p0 sources under $SRC" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c186.XXXXXX)
cp "$WASI_TOML" "$WORKDIR/Cargo.toml.orig"
cp "$P0_RS" "$WORKDIR/p0.rs.orig"
cleanup() {
    cp "$WORKDIR/Cargo.toml.orig" "$WASI_TOML" 2>/dev/null || true
    cp "$WORKDIR/p0.rs.orig" "$P0_RS" 2>/dev/null || true
    rm -f "$TEST_FILE"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

python3 - "$WASI_TOML" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
txt = re.sub(r"(?ms)^\[dev-dependencies\]\n.*?(?=^\[|\Z)", "", txt)
p.write_text(txt, encoding="utf-8")
PY

cat >> "$P0_RS" <<'RS'

#[doc(hidden)]
pub fn vb_c186_run_func() {
    use crate::WasiCtxBuilder;
    use wasi_unstable::WasiUnstable;

    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async {
        let mut ctx = WasiCtxBuilder::new().build_p1();
        WasiUnstable::set_hostcall_fuel(&mut ctx, 100_000);

        let mut mem_buf = vec![0u8; 4096];
        mem_buf[0..8].copy_from_slice(&42u64.to_le_bytes());
        mem_buf[8] = 0u8;
        mem_buf[16..20].copy_from_slice(&1u32.to_le_bytes());
        let mut mem = wiggle::GuestMemory::Unshared(&mut mem_buf);
        let subs = wiggle::GuestPtr::<types::Subscription>::new(0);
        let events = wiggle::GuestPtr::<types::Event>::new(1024);

        let nevents = WasiUnstable::poll_oneoff(&mut ctx, &mut mem, subs, events, 1)
            .await
            .expect("valid p0 poll_oneoff should succeed");
        assert_eq!(nevents, 1);
    });
}

#[doc(hidden)]
pub fn vb_c186_run_sec() {
    use crate::WasiCtxBuilder;
    use wasi_unstable::WasiUnstable;

    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async {
        let mut ctx = WasiCtxBuilder::new().build_p1();
        WasiUnstable::set_hostcall_fuel(&mut ctx, 16);

        let mut mem_buf = vec![0u8; 16384];
        for i in 0..64usize {
            let off = i * 48;
            mem_buf[off..off + 8].copy_from_slice(&(i as u64).to_le_bytes());
            mem_buf[off + 8] = 0u8;
            mem_buf[off + 16..off + 20].copy_from_slice(&1u32.to_le_bytes());
        }
        let mut mem = wiggle::GuestMemory::Unshared(&mut mem_buf);
        let subs = wiggle::GuestPtr::<types::Subscription>::new(0);
        let events = wiggle::GuestPtr::<types::Event>::new(8192);

        let res = WasiUnstable::poll_oneoff(&mut ctx, &mut mem, subs, events, 64).await;
        match res {
            Err(err) => {
                assert!(
                    matches!(err.downcast_ref(), Some(types::Errno::Nomem)),
                    "expected Errno::Nomem from consume_fuel_for_array, got: {err:?}"
                );
            }
            Ok(n) => {
                panic!("VULNERABLE: p0 poll_oneoff bypassed hostcall_fuel=16 and returned Ok({n})");
            }
        }
    });
}
RS

mkdir -p "$(dirname "$TEST_FILE")"
cat > "$TEST_FILE" <<'RS'
#[test]
fn vb_c186_func() {
    wasmtime_wasi::p0::vb_c186_run_func();
}

#[test]
fn vb_c186_sec() {
    wasmtime_wasi::p0::vb_c186_run_sec();
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline -p wasmtime-wasi --no-default-features --features p0,p1 --test vb_c186 vb_c186_func -- --nocapture > "$WORKDIR/func.log" 2>&1; then
    func_ok=1
else
    tail -n 40 "$WORKDIR/func.log" >&2 || true
fi

if cargo test --offline -p wasmtime-wasi --no-default-features --features p0,p1 --test vb_c186 vb_c186_sec -- --nocapture > "$WORKDIR/sec.log" 2>&1; then
    sec_ok=1
else
    tail -n 40 "$WORKDIR/sec.log" >&2 || true
fi

python3 - "$func_ok" "$sec_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C186",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_p0_poll_oneoff_valid": func_ok,
        "sec_p0_poll_oneoff_fuel_enforced": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
