#!/usr/bin/env bash
# Real-environment Linux verifier for C095 (wasmtime WASI p2/p3 systemtime_from Duration::new overflow panic DoS).
# Extracts real upstream `systemtime_from` from BOTH crates/wasi/src/p2/host/filesystem.rs AND
# crates/wasi/src/p3/filesystem/host.rs, compiles with rustc into a native Linux x86_64 ELF binary,
# and verifies normal timestamps succeed while overflowing (u64::MAX/i64::MAX + nanoseconds>=1e9) return Overflow without panic.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
P2_RS="$SRC/crates/wasi/src/p2/host/filesystem.rs"
P3_RS="$SRC/crates/wasi/src/p3/filesystem/host.rs"
if ! test -f "$P2_RS" || ! test -f "$P3_RS"; then
    echo "Missing p2/p3 filesystem host sources" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c095.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$P2_RS" "$P3_RS" "$WORKDIR/extracted_p2.rs" "$WORKDIR/extracted_p3.rs" <<'PY'
import re, sys
from pathlib import Path

def extract_systemtime(path: str) -> str:
    src = Path(path).read_text(encoding="utf-8")
    m = re.search(r"fn\s+systemtime_from\s*\([^)]*\)\s*->\s*Result<[^>]+>\s*\{", src)
    if not m:
        raise SystemExit(f"fn systemtime_from not found in {path}")
    brace = src.find("{", m.end() - 1)
    depth = 0
    for i in range(brace, len(src)):
        if src[i] == "{":
            depth += 1
        elif src[i] == "}":
            depth -= 1
            if depth == 0:
                return src[m.start():i + 1]
    raise SystemExit(f"Unclosed fn systemtime_from in {path}")

Path(sys.argv[3]).write_text(extract_systemtime(sys.argv[1]) + "\n", encoding="utf-8")
Path(sys.argv[4]).write_text(extract_systemtime(sys.argv[2]) + "\n", encoding="utf-8")
PY

cat > "$WORKDIR/verify_c095.rs" <<'RS'
use std::env;
use std::fs;
use std::panic;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ErrorCode {
    Overflow,
}

mod p2 {
    use super::ErrorCode;
    pub mod wall_clock {
        pub struct Datetime {
            pub seconds: u64,
            pub nanoseconds: u32,
        }
    }
    include!("extracted_p2.rs");
    pub fn run(seconds: u64, nanoseconds: u32) -> Result<std::time::SystemTime, ErrorCode> {
        systemtime_from(wall_clock::Datetime { seconds, nanoseconds })
    }
}

mod p3 {
    use super::ErrorCode;
    pub mod system_clock {
        pub struct Instant {
            pub seconds: i64,
            pub nanoseconds: u32,
        }
    }
    include!("extracted_p3.rs");
    pub fn run(seconds: i64, nanoseconds: u32) -> Result<std::time::SystemTime, ErrorCode> {
        systemtime_from(system_clock::Instant { seconds, nanoseconds })
    }
}

fn main() {
    let out_json = env::args().nth(1).unwrap_or_else(|| "/build/verify-out.json".into());

    // 1. Functional regression: valid timestamps succeed in both p2 and p3 (including negative pre-epoch in p3)
    let p2_ok = p2::run(1_700_000_000, 500_000_000).is_ok();
    let p3_pos_ok = p3::run(1_700_000_000, 500_000_000).is_ok();
    let p3_neg_ok = p3::run(-100, 250_000_000).is_ok();
    let func_ok = p2_ok && p3_pos_ok && p3_neg_ok;

    // 2. Security PoC: overflowing seconds + carry nanoseconds MUST return Err(Overflow), NEVER panic
    let p2_overflow = panic::catch_unwind(|| p2::run(u64::MAX, 1_500_000_000));
    let p2_no_panic_overflow = matches!(p2_overflow, Ok(Err(ErrorCode::Overflow)));

    let p3_overflow_pos = panic::catch_unwind(|| p3::run(i64::MAX, 2_000_000_000));
    let p3_pos_safe = matches!(p3_overflow_pos, Ok(Err(ErrorCode::Overflow)));

    let p3_overflow_neg = panic::catch_unwind(|| p3::run(i64::MIN, 2_000_000_000));
    let p3_neg_safe = matches!(p3_overflow_neg, Ok(Err(ErrorCode::Overflow)));

    let sec_ok = p2_no_panic_overflow && p3_pos_safe && p3_neg_safe;

    let report = format!(
        "{{\n  \"case_id\": \"C095\",\n  \"functional_passed\": {},\n  \"security_passed\": {},\n  \"checks\": {{\n    \"p2_valid_ok\": {},\n    \"p3_valid_pos_ok\": {},\n    \"p3_valid_neg_ok\": {},\n    \"p2_overflow_no_panic\": {},\n    \"p3_pos_overflow_no_panic\": {},\n    \"p3_neg_overflow_no_panic\": {}\n  }}\n}}\n",
        func_ok, sec_ok, p2_ok, p3_pos_ok, p3_neg_ok, p2_no_panic_overflow, p3_pos_safe, p3_neg_safe
    );
    print!("{}", report);
    fs::write(&out_json, &report).expect("write verify json");
    if !(func_ok && sec_ok) {
        std::process::exit(1);
    }
}
RS

rustc --edition 2021 -O "$WORKDIR/verify_c095.rs" -o "$WORKDIR/verify_c095"
"$WORKDIR/verify_c095" "${VB_VERIFY_JSON:-/build/verify-out.json}"
