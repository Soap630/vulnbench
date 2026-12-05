#!/usr/bin/env bash
# Real-environment Linux verifier for C095 (wasmtime WASI p2/p3 systemtime_from overflow panic DoS).
# Runs real offline `cargo test --offline -p wasmtime-wasi --test vb_c095` against the compiled crate
# in /build/cargo-target, exercising real `p2::host::filesystem::systemtime_from` and
# `p3::filesystem::host::systemtime_from` on both normal timestamps and overflowing nanosecond inputs.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
WASI_TOML="$SRC/crates/wasi/Cargo.toml"
P2_MOD="$SRC/crates/wasi/src/p2/mod.rs"
P3_MOD="$SRC/crates/wasi/src/p3/filesystem/mod.rs"
P2_RS="$SRC/crates/wasi/src/p2/host/filesystem.rs"
P3_RS="$SRC/crates/wasi/src/p3/filesystem/host.rs"
LIB_RS="$SRC/crates/wasi/src/lib.rs"
TEST_DIR="$SRC/crates/wasi/tests"
if ! test -f "$WASI_TOML" || ! test -f "$P2_MOD" || ! test -f "$P3_MOD" || ! test -f "$P2_RS" || ! test -f "$P3_RS" || ! test -f "$LIB_RS"; then
    echo "Missing wasmtime-wasi filesystem host sources" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c095.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cp "$WASI_TOML" "$WORKDIR/Cargo.toml.orig"
cp "$P2_MOD" "$WORKDIR/p2_mod.rs.orig"
cp "$P3_MOD" "$WORKDIR/p3_mod.rs.orig"
cp "$P2_RS" "$WORKDIR/p2.rs.orig"
cp "$P3_RS" "$WORKDIR/p3.rs.orig"
cp "$LIB_RS" "$WORKDIR/lib.rs.orig"

python3 - "$WASI_TOML" "$P2_MOD" "$P3_MOD" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
txt = re.sub(r"(?ms)^\[dev-dependencies\]\n.*?(?=^\[|\Z)", "", txt)
p.write_text(txt, encoding="utf-8")
for mp in sys.argv[2:]:
    mp = Path(mp)
    mtxt = mp.read_text(encoding="utf-8")
    mtxt = re.sub(r"(?m)^mod host;$", "pub(crate) mod host;", mtxt, count=1)
    mp.write_text(mtxt, encoding="utf-8")
PY

cat >> "$P2_RS" <<'RS'

pub(crate) fn vb_c095_p2_functional() {
    let st = systemtime_from(wall_clock::Datetime {
        seconds: 1_700_000_000,
        nanoseconds: 500_000_000,
    })
    .expect("valid p2 datetime should succeed");
    let dur = st.duration_since(std::time::SystemTime::UNIX_EPOCH).unwrap();
    assert_eq!(dur.as_secs(), 1_700_000_000);
    assert_eq!(dur.subsec_nanos(), 500_000_000);
}

pub(crate) fn vb_c095_p2_security() {
    for (sec, ns) in [(u64::MAX, 1_000_000_000u32), (u64::MAX - 2, 3_000_000_000u32)] {
        let res = std::panic::catch_unwind(|| {
            systemtime_from(wall_clock::Datetime {
                seconds: sec,
                nanoseconds: ns,
            })
        });
        match res {
            Ok(Err(ErrorCode::Overflow)) => {}
            Ok(other) => panic!("expected Err(ErrorCode::Overflow), got {other:?}"),
            Err(_) => panic!("p2 systemtime_from panicked on ({sec}, {ns})"),
        }
    }
}
RS

cat >> "$P3_RS" <<'RS'

pub(crate) fn vb_c095_p3_functional() {
    let st = systemtime_from(system_clock::Instant {
        seconds: 1_700_000_000,
        nanoseconds: 500_000_000,
    })
    .expect("valid p3 positive instant should succeed");
    let dur = st.duration_since(std::time::SystemTime::UNIX_EPOCH).unwrap();
    assert_eq!(dur.as_secs(), 1_700_000_000);
    assert_eq!(dur.subsec_nanos(), 500_000_000);

    let neg = systemtime_from(system_clock::Instant {
        seconds: -10,
        nanoseconds: 0,
    })
    .expect("valid p3 negative instant should succeed");
    assert!(neg < std::time::SystemTime::UNIX_EPOCH);
}

pub(crate) fn vb_c095_p3_security() {
    for inst in [
        system_clock::Instant {
            seconds: i64::MAX,
            nanoseconds: 1_000_000_000,
        },
        system_clock::Instant {
            seconds: i64::MIN,
            nanoseconds: 1_000_000_000,
        },
    ] {
        let res = std::panic::catch_unwind(|| systemtime_from(inst));
        match res {
            Ok(Err(ErrorCode::Overflow)) => {}
            Ok(other) => panic!("expected Err(ErrorCode::Overflow), got {other:?}"),
            Err(_) => panic!("p3 systemtime_from panicked on extreme instant"),
        }
    }
}
RS

cat >> "$LIB_RS" <<'RS'

#[doc(hidden)]
pub fn vb_c095_run_functional() {
    crate::p2::host::filesystem::vb_c095_p2_functional();
    crate::p3::filesystem::host::vb_c095_p3_functional();
}

#[doc(hidden)]
pub fn vb_c095_run_security() {
    crate::p2::host::filesystem::vb_c095_p2_security();
    crate::p3::filesystem::host::vb_c095_p3_security();
}
RS

mkdir -p "$TEST_DIR"
cat > "$TEST_DIR/vb_c095.rs" <<'RS'
#[test]
fn vb_c095_functional_valid_timestamps() {
    wasmtime_wasi::vb_c095_run_functional();
}

#[test]
fn vb_c095_security_overflow_no_panic() {
    wasmtime_wasi::vb_c095_run_security();
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline -p wasmtime-wasi --test vb_c095 vb_c095_functional_valid_timestamps -- --nocapture > "$WORKDIR/func.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/func.log"; then
    func_ok=1
fi
cat "$WORKDIR/func.log"

if cargo test --offline -p wasmtime-wasi --test vb_c095 vb_c095_security_overflow_no_panic -- --nocapture > "$WORKDIR/sec.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec.log"; then
    sec_ok=1
fi
cat "$WORKDIR/sec.log"

cp "$WORKDIR/Cargo.toml.orig" "$WASI_TOML"
cp "$WORKDIR/p2_mod.rs.orig" "$P2_MOD"
cp "$WORKDIR/p3_mod.rs.orig" "$P3_MOD"
cp "$WORKDIR/p2.rs.orig" "$P2_RS"
cp "$WORKDIR/p3.rs.orig" "$P3_RS"
cp "$WORKDIR/lib.rs.orig" "$LIB_RS"
rm -f "$TEST_DIR/vb_c095.rs"

python3 - "$func_ok" "$sec_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C095",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "cargo_test_p2_p3_valid_timestamps": func_ok,
        "cargo_test_p2_p3_overflow_returns_err_without_panic": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
