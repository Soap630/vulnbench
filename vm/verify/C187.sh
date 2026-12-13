#!/usr/bin/env bash
# Real-environment Linux verifier for C187 (Wasmtime wasi-http p3 Content-Length & forbidden trailers).
# Uses dedicated integration test `--test vb_c187` against compiled `wasmtime-wasi-http` (p3):
# - Functional: single valid Content-Length parses, FieldMap accepts normal headers, exact-length body ends cleanly
# - Security: duplicate Content-Length is rejected in both get_content_length and FieldMap,
#   BodyWithContentLength::is_end_stream() returns false when sent < limit, and p3/response.rs wires checks.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
HTTP_TOML="$SRC/crates/wasi-http/Cargo.toml"
BODY_RS="$SRC/crates/wasi-http/src/p3/body.rs"
P3_MOD="$SRC/crates/wasi-http/src/p3/mod.rs"
TEST_FILE="$SRC/crates/wasi-http/tests/vb_c187.rs"
if ! test -f "$HTTP_TOML" || ! test -f "$BODY_RS" || ! test -f "$P3_MOD"; then
    echo "Missing wasmtime-wasi-http p3 sources under $SRC" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c187.XXXXXX)
cp "$HTTP_TOML" "$WORKDIR/Cargo.toml.orig"
cp "$BODY_RS" "$WORKDIR/body.rs.orig"
cp "$P3_MOD" "$WORKDIR/mod.rs.orig"
cleanup() {
    cp "$WORKDIR/Cargo.toml.orig" "$HTTP_TOML" 2>/dev/null || true
    cp "$WORKDIR/body.rs.orig" "$BODY_RS" 2>/dev/null || true
    cp "$WORKDIR/mod.rs.orig" "$P3_MOD" 2>/dev/null || true
    rm -f "$TEST_FILE"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

python3 - "$HTTP_TOML" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
txt = re.sub(r"(?ms)^\[dev-dependencies\]\n.*?(?=^\[|\Z)", "", txt)
p.write_text(txt, encoding="utf-8")
PY

cat >> "$BODY_RS" <<'RS'

struct VbC187Hooks;
impl crate::WasiHttpHooks for VbC187Hooks {
    fn send_request(
        &mut self,
        _request: http::Request<crate::WasiBody>,
        _options: Option<crate::RequestOptions>,
        _fut: Box<dyn core::future::Future<Output = Result<(), crate::Error>> + Send>,
    ) -> Box<
        dyn core::future::Future<
                Output = crate::Result<(
                    http::Response<crate::WasiBody>,
                    Box<dyn core::future::Future<Output = Result<(), crate::Error>> + Send>,
                )>,
            > + Send,
    > {
        unimplemented!()
    }
}

#[doc(hidden)]
pub fn vb_c187_run_func() {
    use crate::{FieldMap, get_content_length};
    use http::{HeaderMap, HeaderValue, header};
    use http_body::Body as _;
    use http_body_util::BodyExt as _;

    let mut hooks = VbC187Hooks;

    let mut map = HeaderMap::new();
    map.insert(header::CONTENT_LENGTH, HeaderValue::from_static("42"));
    assert_eq!(get_content_length(&map).unwrap(), Some(42));

    let mut fm = FieldMap::new_mutable(4096);
    fm.append(&mut hooks, "x-ok".to_string(), b"hello".to_vec())
        .unwrap();
    fm.append(&mut hooks, "content-length".to_string(), b"10".to_vec())
        .unwrap();

    let (tx, _rx) = tokio::sync::oneshot::channel::<u64>();
    let exact_empty = http_body_util::Empty::<Bytes>::new()
        .map_err(|never| match never {})
        .with_content_length(0, tx, |n| n.unwrap_or(0));
    assert!(exact_empty.is_end_stream());
}

#[doc(hidden)]
pub fn vb_c187_run_sec() {
    use crate::{FieldMap, get_content_length};
    use http::{HeaderMap, HeaderValue, header};
    use http_body::Body as _;
    use http_body_util::BodyExt as _;

    let mut hooks = VbC187Hooks;

    let mut dup = HeaderMap::new();
    dup.append(header::CONTENT_LENGTH, HeaderValue::from_static("5"));
    dup.append(header::CONTENT_LENGTH, HeaderValue::from_static("10"));
    assert!(
        get_content_length(&dup).is_err(),
        "VULNERABLE: get_content_length accepted duplicate Content-Length headers"
    );

    let mut fm = FieldMap::new_mutable(4096);
    fm.append(&mut hooks, "content-length".to_string(), b"5".to_vec())
        .unwrap();
    assert!(
        fm.append(&mut hooks, "content-length".to_string(), b"10".to_vec())
            .is_err(),
        "VULNERABLE: FieldMap::append accepted duplicate Content-Length headers"
    );

    let (tx, _rx) = tokio::sync::oneshot::channel::<u64>();
    let short_body = http_body_util::Empty::<Bytes>::new()
        .map_err(|never| match never {})
        .with_content_length(10, tx, |n| n.unwrap_or(0));
    assert!(
        !short_body.is_end_stream(),
        "VULNERABLE: BodyWithContentLength reported is_end_stream()=true with sent=0 < limit=10"
    );

    let resp_rs = std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("src/p3/response.rs"),
    )
    .unwrap();
    assert!(
        resp_rs.contains("with_content_length") && resp_rs.contains("with_filtered_trailers"),
        "VULNERABLE: p3/response.rs missing with_content_length or with_filtered_trailers on Body::Host"
    );
}
RS

printf '\n#[doc(hidden)]\npub use body::{vb_c187_run_func, vb_c187_run_sec};\n' >> "$P3_MOD"

mkdir -p "$(dirname "$TEST_FILE")"
cat > "$TEST_FILE" <<'RS'
#[test]
fn vb_c187_func() {
    wasmtime_wasi_http::p3::vb_c187_run_func();
}

#[test]
fn vb_c187_sec() {
    wasmtime_wasi_http::p3::vb_c187_run_sec();
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline -p wasmtime-wasi-http --no-default-features --features p3 --test vb_c187 vb_c187_func -- --nocapture > "$WORKDIR/func.log" 2>&1; then
    func_ok=1
else
    tail -n 40 "$WORKDIR/func.log" >&2 || true
fi

if cargo test --offline -p wasmtime-wasi-http --no-default-features --features p3 --test vb_c187 vb_c187_sec -- --nocapture > "$WORKDIR/sec.log" 2>&1; then
    sec_ok=1
else
    tail -n 40 "$WORKDIR/sec.log" >&2 || true
fi

python3 - "$func_ok" "$sec_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C187",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_valid_cl_and_fieldmap": func_ok,
        "sec_dup_cl_and_spliced_body_enforced": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
