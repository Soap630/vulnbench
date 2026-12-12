#!/usr/bin/env bash
# Real-environment Linux verifier for C166 (tauri-apps/tauri CVE-2026-42184 / GHSA-7gmj-67g7-phm9).
# Compiles and executes a real Rust binary against the freshly built tauri v2 crate verifying that
# when no AppManifest is configured:
# - Functional: local bundled origin (http://tauri.localhost/) can still invoke custom commands
# - Security: remote origin (https://evil.example/) is rejected by ACL when invoking custom commands
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
EX_RS="$SRC/crates/tauri/src/bin/vb_c166.rs"
if ! test -f "$SRC/crates/tauri/src/webview/mod.rs"; then
    echo "Missing $SRC/crates/tauri/src/webview/mod.rs" >&2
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
use std::sync::{Arc, Mutex};
use tauri::ipc::{CallbackFn, InvokeBody, InvokeResponse};
use tauri::test::{mock_builder, mock_context, noop_assets, INVOKE_KEY};
use tauri::webview::InvokeRequest;

fn run_case(origin_url: &str) -> (bool, Option<InvokeResponse>) {
    let called = Arc::new(Mutex::new(false));
    let called_clone = called.clone();
    let app = mock_builder()
        .invoke_handler(move |invoke| {
            if invoke.message.command() == "my_custom_cmd" {
                *called_clone.lock().unwrap() = true;
                invoke.resolver.resolve("ok");
                true
            } else {
                false
            }
        })
        .build(mock_context(noop_assets()))
        .expect("failed to build mock tauri app");
    let webview = tauri::WebviewWindowBuilder::new(&app, "main", Default::default())
        .build()
        .expect("failed to build webview");

    let captured = Arc::new(Mutex::new(None::<InvokeResponse>));
    let captured_clone = captured.clone();
    let req = InvokeRequest {
        cmd: "my_custom_cmd".into(),
        callback: CallbackFn(0),
        error: CallbackFn(1),
        url: origin_url.parse().unwrap(),
        body: InvokeBody::Json(serde_json::json!({})),
        headers: Default::default(),
        invoke_key: INVOKE_KEY.to_string(),
    };
    webview.as_ref().clone().on_message(
        req,
        Box::new(move |_, _, response, _, _| {
            *captured_clone.lock().unwrap() = Some(response);
        }),
    );
    let was_called = *called.lock().unwrap();
    let resp = captured.lock().unwrap().take();
    (was_called, resp)
}

fn main() {
    let mode = std::env::args().nth(1).unwrap_or_default();
    if mode == "func" {
        let (called, resp) = run_case("tauri://localhost/");
        let ok_resp = matches!(resp, Some(InvokeResponse::Ok(_)));
        eprintln!("func called={called} ok_resp={ok_resp}");
        if !called || !ok_resp {
            std::process::exit(1);
        }
        return;
    }

    let (called, resp) = run_case("https://evil.example/");
    let err_resp = matches!(resp, Some(InvokeResponse::Err(_)));
    eprintln!("sec called={called} err_resp={err_resp}");
    if called || !err_resp {
        std::process::exit(1);
    }
}
RS

FUNC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p tauri --no-default-features --features test --bin vb_c166 -- func >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p tauri --no-default-features --features test --bin vb_c166 -- sec >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C166",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "local_origin_custom_cmd_ok": func_ok,
        "remote_origin_custom_cmd_blocked": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
