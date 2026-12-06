#!/usr/bin/env bash
# Real-environment Linux verifier for C149 (bytecodealliance/wasmtime GHSA-35p2-p2r3-gq9w).
# Compiles and executes a real Rust harness invoking outgoing_handler::Host::handle
# on requests with Content-Length mismatch or malformed Content-Length without calling body().
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
EX_RS="$SRC/crates/wasi-http/src/bin/vb_c149.rs"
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
use bytes::Bytes;
use http_body_util::{BodyExt, Empty};
use std::future::Future;
use std::sync::{
    Arc,
    atomic::{AtomicUsize, Ordering},
};
use wasmtime::component::ResourceTable;
use wasmtime_wasi_http::p2::bindings::http::{
    outgoing_handler::Host as OutgoingHandlerHost,
    types::{HostFields, HostOutgoingRequest, Scheme},
};
use wasmtime_wasi_http::{Error, RequestOptions, Result, WasiBody, WasiHttpCtx, WasiHttpCtxView, WasiHttpHooks};

struct RecordingHooks {
    sent: Arc<AtomicUsize>,
}

impl WasiHttpHooks for RecordingHooks {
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
        self.sent.fetch_add(1, Ordering::SeqCst);
        Box::new(async move {
            let body = Empty::<Bytes>::new()
                .map_err(|_| unreachable!())
                .boxed_unsync();
            let resp = http::Response::builder().status(200).body(body).unwrap();
            let io: Box<dyn Future<Output = std::result::Result<(), Error>> + Send> =
                Box::new(async { Ok(()) });
            Ok((resp, io))
        })
    }
}

fn build_request(view: &mut WasiHttpCtxView<'_>, cl: Option<&str>) -> wasmtime::component::Resource<wasmtime_wasi_http::p2::types::HostOutgoingRequest> {
    let mut entries = Vec::new();
    if let Some(val) = cl {
        entries.push(("content-length".to_string(), val.as_bytes().to_vec()));
    }
    let fields = HostFields::from_list(view, entries).unwrap();
    let req = HostOutgoingRequest::new(view, fields).unwrap();
    HostOutgoingRequest::set_scheme(view, wasmtime::component::Resource::new_borrow(req.rep()), Some(Scheme::Http)).unwrap().unwrap();
    HostOutgoingRequest::set_authority(view, wasmtime::component::Resource::new_borrow(req.rep()), Some("127.0.0.1:8080".to_string())).unwrap().unwrap();
    HostOutgoingRequest::set_path_with_query(view, wasmtime::component::Resource::new_borrow(req.rep()), Some("/test".to_string())).unwrap().unwrap();
    req
}

fn main() {
    let mode = std::env::args().nth(1).unwrap_or_default();
    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap();
    rt.block_on(async move {
        let sent = Arc::new(AtomicUsize::new(0));
        let mut table = ResourceTable::new();
        let mut ctx = WasiHttpCtx::new();
        let mut hooks = RecordingHooks { sent: sent.clone() };
        let mut view = WasiHttpCtxView {
            hooks: &mut hooks,
            table: &mut table,
            ctx: &mut ctx,
        };

        if mode == "func" {
            let r1 = build_request(&mut view, None);
            let r2 = build_request(&mut view, Some("0"));
            if OutgoingHandlerHost::handle(&mut view, r1, None).is_err() {
                eprintln!("normal GET without Content-Length failed");
                std::process::exit(1);
            }
            if OutgoingHandlerHost::handle(&mut view, r2, None).is_err() {
                eprintln!("normal GET with Content-Length: 0 failed");
                std::process::exit(1);
            }
            if sent.load(Ordering::SeqCst) != 2 {
                eprintln!("expected 2 sent requests, got {}", sent.load(Ordering::SeqCst));
                std::process::exit(1);
            }
            return;
        }

        let r_mismatch1 = build_request(&mut view, Some("100"));
        let res_mismatch1 = OutgoingHandlerHost::handle(&mut view, r_mismatch1, None);
        let r_mismatch2 = build_request(&mut view, Some("42"));
        let res_mismatch2 = OutgoingHandlerHost::handle(&mut view, r_mismatch2, None);
        if res_mismatch1.is_ok() || res_mismatch2.is_ok() || sent.load(Ordering::SeqCst) != 0 {
            eprintln!(
                "mismatch1_ok={} mismatch2_ok={} sent={}",
                res_mismatch1.is_ok(),
                res_mismatch2.is_ok(),
                sent.load(Ordering::SeqCst)
            );
            std::process::exit(1);
        }
    });
}
RS

FUNC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime-wasi-http --no-default-features --features p2 --bin vb_c149 -- func >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime-wasi-http --no-default-features --features p2 --bin vb_c149 -- sec >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C149",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "valid_empty_body_requests_ok": func_ok,
        "bad_content_length_without_body_rejected": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
