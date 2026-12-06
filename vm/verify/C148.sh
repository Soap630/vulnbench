#!/usr/bin/env bash
# Real-environment Linux verifier for C148 (bytecodealliance/wasmtime CVE-2026-119139 / GHSA-m6w2-jwq2-cv2c).
# Compiles and executes a real Rust harness calling WasiHttpCtxView::set_path_with_query
# on valid relative paths vs absolute URIs / asterisk-form / bare segments.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
EX_RS="$SRC/crates/wasi-http/src/bin/vb_c148.rs"
if ! test -f "$SRC/crates/wasi-http/Cargo.toml"; then
    echo "Missing crates/wasi-http/Cargo.toml" >&2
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
use std::future::Future;
use wasmtime::component::{Resource, ResourceTable};
use wasmtime_wasi_http::p2::bindings::http::types::{HostFields, HostOutgoingRequest};
use wasmtime_wasi_http::{Error, RequestOptions, Result, WasiBody, WasiHttpCtx, WasiHttpCtxView, WasiHttpHooks};

struct DummyHooks;
impl WasiHttpHooks for DummyHooks {
    fn send_request(
        &mut self,
        _request: http::Request<WasiBody>,
        _options: Option<RequestOptions>,
        _fut: Box<dyn Future<Output = std::result::Result<(), Error>> + Send>,
    ) -> Box<
        dyn Future<
                Output = Result<(
                    http::Response<WasiBody>,
                    Box<dyn Future<Output = std::result::Result<(), Error>> + Send>,
                )>,
            > + Send,
    > {
        unreachable!()
    }
}

fn main() {
    let mode = std::env::args().nth(1).unwrap_or_default();
    let mut table = ResourceTable::new();
    let mut ctx = WasiHttpCtx::new();
    let mut hooks = DummyHooks;
    let mut view = WasiHttpCtxView {
        hooks: &mut hooks,
        table: &mut table,
        ctx: &mut ctx,
    };

    let fields = HostFields::new(&mut view).unwrap();
    let req = HostOutgoingRequest::new(&mut view, fields).unwrap();

    if mode == "func" {
        for valid in ["/api/v1?x=1", "", "?query=1", "/"] {
            let res = HostOutgoingRequest::set_path_with_query(&mut view, Resource::new_borrow(req.rep()), Some(valid.to_string())).unwrap();
            if res.is_err() {
                eprintln!("valid path_with_query rejected: {valid:?}");
                std::process::exit(1);
            }
        }
        return;
    }

    for bad in ["http://evil.example/admin", "https://attacker.test/", "*", "relative/path"] {
        let res = HostOutgoingRequest::set_path_with_query(&mut view, Resource::new_borrow(req.rep()), Some(bad.to_string())).unwrap();
        if res.is_ok() {
            eprintln!("malicious path_with_query accepted: {bad:?}");
            std::process::exit(1);
        }
    }
}
RS

FUNC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime-wasi-http --no-default-features --features p2 --bin vb_c148 -- func >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime-wasi-http --no-default-features --features p2 --bin vb_c148 -- sec >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C148",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "valid_paths_accepted": func_ok,
        "absolute_and_malformed_paths_rejected": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
