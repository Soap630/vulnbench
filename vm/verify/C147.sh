#!/usr/bin/env bash
# Real-environment Linux verifier for C147 (bytecodealliance/wasmtime GHSA-x458-683q-v8q6).
# Spawns a real loopback HTTP/1.1 TCP server inside the offline container and calls
# wasmtime_wasi_http::default_send_request with normal vs Duration::ZERO between_bytes_timeout.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
EX_RS="$SRC/crates/wasi-http/src/bin/vb_c147.rs"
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
use http::Request;
use http_body_util::{BodyExt, Empty};
use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use wasmtime_wasi_http::{Error, RequestOptions, default_send_request};

async fn start_server() -> std::net::SocketAddr {
    let listener = TcpListener::bind("127.0.0.1:0").await.expect("bind failed");
    let addr = listener.local_addr().unwrap();
    tokio::spawn(async move {
        if let Ok((mut sock, _)) = listener.accept().await {
            let mut buf = [0u8; 1024];
            let _ = sock.read(&mut buf).await;
            let resp = b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok";
            let _ = sock.write_all(resp).await;
            let _ = sock.shutdown().await;
        }
    });
    addr
}

fn make_req(addr: std::net::SocketAddr) -> Request<http_body_util::combinators::UnsyncBoxBody<Bytes, Error>> {
    let body = Empty::<Bytes>::new()
        .map_err(|_| unreachable!())
        .boxed_unsync();
    Request::builder()
        .method("GET")
        .uri(format!("http://{addr}/hello"))
        .header("host", addr.to_string())
        .body(body)
        .unwrap()
}

fn main() {
    let mode = std::env::args().nth(1).unwrap_or_default();
    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .unwrap();
    let ok = rt.block_on(async move {
        let addr = start_server().await;
        if mode == "func" {
            let opts = RequestOptions {
                connect_timeout: Some(Duration::from_secs(5)),
                first_byte_timeout: Some(Duration::from_secs(5)),
                between_bytes_timeout: Some(Duration::from_secs(5)),
            };
            let (res, io) = match default_send_request(make_req(addr), Some(opts)).await {
                Ok(v) => v,
                Err(e) => {
                    eprintln!("func default_send_request failed: {e:?}");
                    return false;
                }
            };
            tokio::spawn(async move { let _ = io.await; });
            let status = res.status().as_u16();
            let collected = res.into_body().collect().await;
            match collected {
                Ok(c) => status == 200 && c.to_bytes().as_ref() == b"ok",
                Err(e) => {
                    eprintln!("func body collect failed: {e:?}");
                    false
                }
            }
        } else {
            let handle = tokio::spawn(async move {
                let opts = RequestOptions {
                    connect_timeout: Some(Duration::from_secs(5)),
                    first_byte_timeout: Some(Duration::from_secs(5)),
                    between_bytes_timeout: Some(Duration::ZERO),
                };
                match default_send_request(make_req(addr), Some(opts)).await {
                    Ok((res, io)) => {
                        tokio::spawn(async move { let _ = io.await; });
                        let _ = res.into_body().collect().await;
                        true
                    }
                    Err(_) => true,
                }
            });
            match handle.await {
                Ok(v) => v,
                Err(join_err) => {
                    eprintln!("zero between_bytes_timeout panicked: {join_err:?}");
                    false
                }
            }
        }
    });
    if !ok {
        std::process::exit(1);
    }
}
RS

FUNC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime-wasi-http --no-default-features --features default-send-request --bin vb_c147 -- func >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime-wasi-http --no-default-features --features default-send-request --bin vb_c147 -- sec >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C147",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "loopback_http_request_ok": func_ok,
        "zero_between_bytes_timeout_no_panic": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
