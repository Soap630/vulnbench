#!/usr/bin/env bash
# Real-environment Linux verifier for C124 (rust-openssl/rust-openssl CVE-2026-41898).
# Compiles and executes real Rust FFI tests linked against Debian 13 libssl, invoking
# raw_psk_client / raw_psk_server / raw_stateless_cookie_generate with real OpenSSL SSL*.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
TARGET_RS="$SRC/openssl/src/ssl/callbacks.rs"
if ! test -f "$TARGET_RS"; then
    echo "Missing $TARGET_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c124.XXXXXX)
trap 'cp "$WORKDIR/callbacks.rs.orig" "$TARGET_RS" 2>/dev/null || true; rm -rf "$WORKDIR"' EXIT

cp "$TARGET_RS" "$WORKDIR/callbacks.rs.orig"
cat >> "$TARGET_RS" <<'RS'

#[cfg(test)]
mod vb_c124_verify {
    use super::*;
    use crate::ssl::{Ssl, SslContext, SslMethod};

    type PskClientFn = fn(&mut SslRef, Option<&[u8]>, &mut [u8], &mut [u8]) -> Result<usize, ErrorStack>;
    type PskServerFn = fn(&mut SslRef, Option<&[u8]>, &mut [u8]) -> Result<usize, ErrorStack>;
    type CookieFn = fn(&mut SslRef, &mut [u8]) -> Result<usize, ErrorStack>;

    #[test]
    fn vb_c124_functional_valid_psk_lengths() {
        let client_cb: PskClientFn = |_ssl, _hint, identity, psk| {
            identity[..3].copy_from_slice(b"id\0");
            psk[..4].copy_from_slice(b"key1");
            Ok(4)
        };
        let mut ctx_builder = SslContext::builder(SslMethod::tls()).unwrap();
        ctx_builder.set_psk_client_callback(client_cb);
        let ctx = ctx_builder.build();
        let ssl = Ssl::new(&ctx).unwrap();
        let ssl_ptr = ssl.as_ptr();

        let mut id_buf = [0u8; 16];
        let mut psk_buf = [0u8; 16];
        let clen = unsafe {
            raw_client_psk::<PskClientFn>(
                ssl_ptr,
                std::ptr::null(),
                id_buf.as_mut_ptr() as *mut c_char,
                id_buf.len() as c_uint,
                psk_buf.as_mut_ptr(),
                psk_buf.len() as c_uint,
            )
        };
        assert_eq!(clen, 4, "valid psk client length should succeed");
    }

    #[test]
    fn vb_c124_security_oob_callback_lengths_rejected() {
        // 1. PSK client callback returning length > max_psk_len must be rejected with 0
        let client_cb: PskClientFn = |_ssl, _hint, _identity, psk| Ok(psk.len() + 64);
        let mut ctx_c = SslContext::builder(SslMethod::tls()).unwrap();
        ctx_c.set_psk_client_callback(client_cb);
        let ssl_c = Ssl::new(&ctx_c.build()).unwrap();
        let mut id_buf = [0u8; 16];
        let mut psk_buf = [0u8; 16];
        let clen = unsafe {
            raw_client_psk::<PskClientFn>(
                ssl_c.as_ptr(),
                std::ptr::null(),
                id_buf.as_mut_ptr() as *mut c_char,
                id_buf.len() as c_uint,
                psk_buf.as_mut_ptr(),
                psk_buf.len() as c_uint,
            )
        };
        assert_eq!(clen, 0, "VULNERABLE: raw_client_psk returned out-of-bounds length {clen}");

        // 2. PSK server callback returning length > max_psk_len must be rejected with 0
        let server_cb: PskServerFn = |_ssl, _identity, psk| Ok(psk.len() + 64);
        let mut ctx_s = SslContext::builder(SslMethod::tls()).unwrap();
        ctx_s.set_psk_server_callback(server_cb);
        let ssl_s = Ssl::new(&ctx_s.build()).unwrap();
        let slen = unsafe {
            raw_server_psk::<PskServerFn>(
                ssl_s.as_ptr(),
                std::ptr::null(),
                psk_buf.as_mut_ptr(),
                psk_buf.len() as c_uint,
            )
        };
        assert_eq!(slen, 0, "VULNERABLE: raw_server_psk returned out-of-bounds length {slen}");

        // 3. Stateless cookie generate callback returning length > SSL_COOKIE_LENGTH must return 0
        let cookie_cb: CookieFn = |_ssl, buf| Ok(buf.len() + 32);
        let mut ctx_k = SslContext::builder(SslMethod::tls()).unwrap();
        ctx_k.set_stateless_cookie_generate_cb(cookie_cb);
        let ssl_k = Ssl::new(&ctx_k.build()).unwrap();
        let mut cookie_buf = [0u8; ffi::SSL_COOKIE_LENGTH as usize];
        let mut cookie_len: size_t = 0;
        let kret = unsafe {
            raw_stateless_cookie_generate::<CookieFn>(
                ssl_k.as_ptr(),
                cookie_buf.as_mut_ptr(),
                &mut cookie_len,
            )
        };
        assert_eq!(kret, 0, "VULNERABLE: raw_stateless_cookie_generate accepted OOB length {cookie_len}");
    }
}
RS

FUNC_OK=false
if cargo test --manifest-path "$SRC/Cargo.toml" --offline --locked -p openssl --lib vb_c124_functional_valid_psk_lengths -- --nocapture >/dev/null 2>&1; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo test --manifest-path "$SRC/Cargo.toml" --offline --locked -p openssl --lib vb_c124_security_oob_callback_lengths_rejected -- --nocapture >/dev/null 2>&1; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C124",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "valid_psk_callback_ok": func_ok,
        "oob_psk_and_cookie_lengths_rejected": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
