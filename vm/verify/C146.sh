#!/usr/bin/env bash
# Real-environment Linux verifier for C146 (bytecodealliance/wasmtime CVE-2026-115381 / GHSA-gqmc-89g8-p25r).
# Compiles and executes a real Rust harness against wasmtime-wasi verifying that
# SinkOutputStream::check_write and StdioOutputStream::check_write return bounded capacities
# (<= 256 KiB) instead of usize::MAX / 1 MiB.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
EX_RS="$SRC/crates/wasi/src/bin/vb_c146.rs"
if ! test -f "$SRC/crates/wasi/Cargo.toml"; then
    echo "Missing crates/wasi/Cargo.toml" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0
export RUSTFLAGS="${RUSTFLAGS:-} -A dangerous_implicit_autorefs"

cleanup() {
    rm -f "$EX_RS"
}
trap cleanup EXIT

mkdir -p "$(dirname "$EX_RS")"
cat > "$EX_RS" <<'RS'
use bytes::Bytes;
use wasmtime_wasi::cli::{IsTerminal, StdoutStream};
use wasmtime_wasi::p2::pipe::SinkOutputStream;
use wasmtime_wasi_io::streams::OutputStream;

struct DummyStdout;
impl IsTerminal for DummyStdout {
    fn is_terminal(&self) -> bool { false }
}
impl StdoutStream for DummyStdout {
    fn async_stream(&self) -> Box<dyn tokio::io::AsyncWrite + Send + Sync> {
        Box::new(tokio::io::sink())
    }
}

fn main() {
    let mode = std::env::args().nth(1).unwrap_or_default();
    let mut sink = SinkOutputStream;
    let cap = sink.check_write().expect("check_write failed");
    if mode == "func" {
        if cap == 0 {
            eprintln!("SinkOutputStream::check_write returned 0");
            std::process::exit(1);
        }
        sink.write(Bytes::from_static(b"hello wasi")).expect("write failed");
        sink.flush().expect("flush failed");
        let stdout_impl = DummyStdout;
        let mut s = stdout_impl.p2_stream();
        let sc = s.check_write().expect("stdout check_write failed");
        if sc == 0 {
            eprintln!("StdioOutputStream::check_write returned 0");
            std::process::exit(1);
        }
        return;
    }
    let stdout_impl = DummyStdout;
    let mut s = stdout_impl.p2_stream();
    let sc = s.check_write().expect("stdout check_write failed");
    eprintln!("sink_check_write={} stdout_check_write={}", cap, sc);
    if cap > 256 * 1024 || sc > 256 * 1024 {
        std::process::exit(1);
    }
}
RS

FUNC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime-wasi --no-default-features --bin vb_c146 -- func >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime-wasi --no-default-features --bin vb_c146 -- sec >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C146",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "streams_write_ok": func_ok,
        "check_write_bounded": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
