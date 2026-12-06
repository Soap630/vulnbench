#!/usr/bin/env bash
# Real-environment Linux verifier for C151 (tauri-apps/tauri CVE-2026-25891 / GHSA-v2r5-22p8-7f6q).
# Compiles and executes a real Rust harness against tauri's IPC message_handler and parse_invoke_request
# verifying that legitimate initialized-frame IPC calls succeed while missing/forged invoke keys are rejected.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
PROTO_RS="$SRC/core/tauri/src/ipc/protocol.rs"
LIB_RS="$SRC/core/tauri/src/lib.rs"
EX_RS="$SRC/core/tauri/src/bin/vb_c151.rs"
if ! test -f "$PROTO_RS"; then
    echo "Missing $PROTO_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0
export RUSTFLAGS="${RUSTFLAGS:-} -A dangerous_implicit_autorefs"

WORKDIR=$(mktemp -d /tmp/verify-c151.XXXXXX)
cleanup() {
    cp "$WORKDIR/protocol.rs.orig" "$PROTO_RS" 2>/dev/null || true
    cp "$WORKDIR/lib.rs.orig" "$LIB_RS" 2>/dev/null || true
    rm -f "$EX_RS"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

cp "$PROTO_RS" "$WORKDIR/protocol.rs.orig"
cp "$LIB_RS" "$WORKDIR/lib.rs.orig"

cat >> "$PROTO_RS" <<'RS'

#[doc(hidden)]
pub fn __vb_c151_extract_key<R: Runtime>(manager: &AppManager<R>) -> Option<String> {
    fn unescape_single(s: &str) -> String {
        let mut out = String::with_capacity(s.len());
        let mut chars = s.chars();
        while let Some(c) = chars.next() {
            if c == '\\' {
                match chars.next() {
                    Some('\'') => out.push('\''),
                    Some('\\') => out.push('\\'),
                    Some('n') => out.push('\n'),
                    Some('r') => out.push('\r'),
                    Some('t') => out.push('\t'),
                    Some(other) => {
                        out.push('\\');
                        out.push(other);
                    }
                    None => out.push('\\'),
                }
            } else {
                out.push(c);
            }
        }
        out
    }
    let script = &manager.webview.invoke_initialization_script;
    let marker = "__TAURI_INVOKE_KEY__";
    for line in script.lines() {
        let t = line.trim();
        if t.starts_with("const __TAURI_INVOKE_KEY__") || t.starts_with("let __TAURI_INVOKE_KEY__") {
            let rhs = t.split_once('=')?.1.trim().trim_end_matches(';').trim();
            if let Some(inner) = rhs.strip_prefix("JSON.parse(").and_then(|s| s.strip_suffix(')')) {
                let inner = inner.trim();
                if let Some(sq) = inner.strip_prefix('\'').and_then(|s| s.strip_suffix('\'')) {
                    let unesc = unescape_single(sq);
                    return serde_json::from_str::<String>(&unesc).ok().or(Some(unesc));
                }
                if let Ok(js) = serde_json::from_str::<String>(inner) {
                    return serde_json::from_str::<String>(&js).ok().or(Some(js));
                }
            }
            if let Ok(s) = serde_json::from_str::<String>(rhs) {
                return Some(s);
            }
            if let Some(sq) = rhs.strip_prefix('\'').and_then(|s| s.strip_suffix('\'')) {
                return Some(unescape_single(sq));
            }
            eprintln!("WARN: could not parse invoke_key rhs={rhs:?}");
        }
    }
    let _ = marker;
    None
}

#[doc(hidden)]
pub fn __vb_c151_dispatch_message<R: Runtime>(
    manager: &AppManager<R>,
    label: &str,
    body_json: String,
) {
    let req = http::Request::builder()
        .uri("http://tauri.localhost/")
        .body(body_json)
        .unwrap();
    handle_ipc_message(req, manager, label);
}

#[doc(hidden)]
pub fn __vb_c151_parse_post<R: Runtime>(
    manager: &AppManager<R>,
    invoke_key: Option<&str>,
) -> bool {
    let mut builder = http::Request::builder()
        .method(http::Method::POST)
        .uri("http://ipc.localhost/ping")
        .header("Origin", "http://tauri.localhost")
        .header("Content-Type", "application/json")
        .header("Tauri-Callback", "0")
        .header("Tauri-Error", "1");
    if let Some(k) = invoke_key {
        builder = builder.header("Tauri-Invoke-Key", k);
    }
    let req = builder.body(b"{}".to_vec()).unwrap();
    parse_invoke_request(manager, req).is_ok()
}
RS

cat >> "$LIB_RS" <<'RS'

#[doc(hidden)]
pub mod __vb_c151 {
    use crate::sealed::ManagerBase;

    pub fn extract_key<R: crate::Runtime>(app: &crate::App<R>) -> Option<String> {
        crate::ipc::protocol::__vb_c151_extract_key(app.manager())
    }

    pub fn dispatch_message<R: crate::Runtime>(app: &crate::App<R>, label: &str, body_json: String) {
        crate::ipc::protocol::__vb_c151_dispatch_message(app.manager(), label, body_json)
    }

    pub fn parse_post<R: crate::Runtime>(app: &crate::App<R>, invoke_key: Option<&str>) -> bool {
        crate::ipc::protocol::__vb_c151_parse_post(app.manager(), invoke_key)
    }
}
RS

mkdir -p "$(dirname "$EX_RS")"
cat > "$EX_RS" <<'RS'
use std::sync::atomic::{AtomicUsize, Ordering};

static HITS: AtomicUsize = AtomicUsize::new(0);

#[tauri::command]
fn ping() -> &'static str {
    HITS.fetch_add(1, Ordering::SeqCst);
    "pong"
}

fn main() {
    let mode = std::env::args().nth(1).unwrap_or_default();
    let app = tauri::test::mock_builder()
        .invoke_handler(tauri::generate_handler![ping])
        .build(tauri::test::mock_context(tauri::test::noop_assets()))
        .expect("failed to build mock tauri app");
    let _webview = tauri::WebviewWindowBuilder::new(&app, "main", Default::default())
        .build()
        .expect("failed to build webview");
    let key = tauri::__vb_c151::extract_key(&app);

    if mode == "func" {
        let body = match &key {
            Some(k) => serde_json::json!({
                "cmd": "ping",
                "callback": 0,
                "error": 1,
                "payload": {},
                "__TAURI_INVOKE_KEY__": k,
            })
            .to_string(),
            None => serde_json::json!({
                "cmd": "ping",
                "callback": 0,
                "error": 1,
                "payload": {},
            })
            .to_string(),
        };
        tauri::__vb_c151::dispatch_message(&app, "main", body);
        let post_ok = tauri::__vb_c151::parse_post(&app, key.as_deref());
        let hits = HITS.load(Ordering::SeqCst);
        eprintln!("func hits={hits} post_ok={post_ok} has_key={}", key.is_some());
        if hits != 1 || !post_ok {
            std::process::exit(1);
        }
        return;
    }

    let no_key_body = serde_json::json!({
        "cmd": "ping",
        "callback": 0,
        "error": 1,
        "payload": {},
    })
    .to_string();
    tauri::__vb_c151::dispatch_message(&app, "main", no_key_body);

    let forged_body = serde_json::json!({
        "cmd": "ping",
        "callback": 0,
        "error": 1,
        "payload": {},
        "__TAURI_INVOKE_KEY__": "forged-third-party-iframe-key",
    })
    .to_string();
    tauri::__vb_c151::dispatch_message(&app, "main", forged_body);

    let post_without_key_accepted = tauri::__vb_c151::parse_post(&app, None);
    let hits = HITS.load(Ordering::SeqCst);
    eprintln!(
        "sec hits={hits} post_without_key_accepted={post_without_key_accepted} has_key={}",
        key.is_some()
    );
    if hits != 0 || post_without_key_accepted || key.is_none() {
        std::process::exit(1);
    }
}
RS

FUNC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p tauri --no-default-features --features test,raw-window-handle/std --bin vb_c151 -- func >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p tauri --no-default-features --features test,raw-window-handle/std --bin vb_c151 -- sec >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C151",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "valid_frame_ipc_invokes_command": func_ok,
        "missing_or_forged_invoke_key_blocked": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
