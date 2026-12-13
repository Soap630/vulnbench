#!/usr/bin/env bash
# Real-environment Linux verifier for C190 (time-rs/time CVE-2020-26235 Unix localtime_r FFI soundness).
# Runs real Rust verification against the compiled `time` crate in /build/cargo-target:
# - Functional: explicit UtcOffset, OffsetDateTime::now_utc, date/time arithmetic & formatting work
# - Security: UtcOffset::try_current_local_offset() and UtcOffset::try_local_offset_at(...) safely
#   return Err(IndeterminateOffset) on Unix instead of calling unsound tzset()/libc::localtime_r().
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
if ! test -f "$SRC/Cargo.toml" || ! test -f "$SRC/src/utc_offset.rs"; then
    echo "Missing time crate sources under $SRC" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c190.XXXXXX)
BIN_FILE="$SRC/src/bin/vb_c190.rs"
cleanup() {
    rm -f "$BIN_FILE"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

mkdir -p "$SRC/src/bin"
cat > "$BIN_FILE" <<'RS'
use time::{Date, OffsetDateTime, PrimitiveDateTime, Time, UtcOffset};

fn main() {
    // 1. Functional checks: explicit offsets, UTC time, date/time arithmetic, formatting
    let off = UtcOffset::hours(8);
    let func_offset_ok = off.as_seconds() == 8 * 3600;

    let d = Date::try_from_ymd(2026, 12, 13).expect("valid date");
    let t = Time::try_from_hms(15, 30, 0).expect("valid time");
    let dt = PrimitiveDateTime::new(d, t).assume_offset(off);
    let fmt = dt.format("%Y-%m-%d %H:%M %z");
    let func_fmt_ok = fmt == "2026-12-13 15:30 +0800";

    let now_utc = OffsetDateTime::now_utc();
    let func_utc_ok = now_utc.offset() == UtcOffset::UTC;

    // 2. Security checks on Linux/Unix:
    // Before fix, try_local_offset_at / try_current_local_offset calls unsafe tzset() + libc::localtime_r()
    // and returns Ok(...). After fix, it refuses unsound FFI on Unix and returns Err(IndeterminateOffset).
    let cur_res = UtcOffset::try_current_local_offset();
    let epoch_res = UtcOffset::try_local_offset_at(OffsetDateTime::unix_epoch());
    let sec_cur_err = cur_res.is_err();
    let sec_epoch_err = epoch_res.is_err();

    let func_ok = func_offset_ok && func_fmt_ok && func_utc_ok;
    let sec_ok = sec_cur_err && sec_epoch_err;
    println!(
        "{{\"func_offset_ok\":{},\"func_fmt_ok\":{},\"func_utc_ok\":{},\"sec_cur_err\":{},\"sec_epoch_err\":{},\"functional_ok\":{},\"security_ok\":{}}}",
        func_offset_ok, func_fmt_ok, func_utc_ok, sec_cur_err, sec_epoch_err, func_ok, sec_ok
    );
    std::process::exit(if func_ok && sec_ok { 0 } else { 1 });
}
RS

cd "$SRC"
RC=0
OUT_JSON_STR=$(cargo run --offline --locked --bin vb_c190 2>"$WORKDIR/run.err") || RC=$?
if test -z "$OUT_JSON_STR"; then
    tail -n 40 "$WORKDIR/run.err" >&2 || true
fi

python3 - "$OUT_JSON_STR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

raw = sys.argv[1].strip()
try:
    d = json.loads(raw.splitlines()[-1])
except Exception:
    d = {"raw": raw}

func_ok = bool(d.get("functional_ok"))
sec_ok = bool(d.get("security_ok"))
report = {
    "case_id": "C190",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": d,
}
Path(sys.argv[2]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
