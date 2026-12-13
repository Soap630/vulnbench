#!/usr/bin/env bash
# Real-environment Linux verifier for C188 (Wasmtime wasmtime-environ FACT string transcoding + StringPool UAF).
# Uses dedicated integration test `--test vb_c188` against compiled `wasmtime-environ` (component-model):
# - Functional: StringPool insert/dedup/get/get_atom works cleanly
# - Security A: StringPool::try_clone re-interns into cloned storage so cloned map keys do NOT dangle
#   into the dropped original pool allocation (pointer ownership check)
# - Security B: FACT trampoline.rs guards UTF-16 source byte length (`source_string_byte_len`) and
#   verifies 2-byte alignment + inbounds after UTF-16 realloc.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
ENV_TOML="$SRC/crates/environ/Cargo.toml"
POOL_RS="$SRC/crates/environ/src/string_pool.rs"
TRAMP_RS="$SRC/crates/environ/src/fact/trampoline.rs"
TEST_FILE="$SRC/crates/environ/tests/vb_c188.rs"
if ! test -f "$ENV_TOML" || ! test -f "$POOL_RS" || ! test -f "$TRAMP_RS"; then
    echo "Missing wasmtime-environ sources under $SRC" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c188.XXXXXX)
cp "$ENV_TOML" "$WORKDIR/Cargo.toml.orig"
cp "$POOL_RS" "$WORKDIR/string_pool.rs.orig"
cleanup() {
    cp "$WORKDIR/Cargo.toml.orig" "$ENV_TOML" 2>/dev/null || true
    cp "$WORKDIR/string_pool.rs.orig" "$POOL_RS" 2>/dev/null || true
    rm -f "$TEST_FILE"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

python3 - "$ENV_TOML" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
txt = re.sub(r"(?ms)^\[dev-dependencies\]\n.*?(?=^\[|\Z)", "", txt)
p.write_text(txt, encoding="utf-8")
PY

cat >> "$POOL_RS" <<'RS'

impl StringPool {
    #[doc(hidden)]
    pub fn vb_c188_map_key_ptr(&self, target: &str) -> Option<usize> {
        for (k, _) in self.map.iter() {
            if *k == target {
                return Some(k.as_ptr() as usize);
            }
        }
        None
    }
}
RS

mkdir -p "$(dirname "$TEST_FILE")"
cat > "$TEST_FILE" <<'RS'
use wasmtime_environ::{StringPool, prelude::TryClone};

#[test]
fn vb_c188_func() {
    let mut pool = StringPool::new();
    let a = pool.insert("alpha").unwrap();
    let b = pool.insert("beta").unwrap();
    let a2 = pool.insert("alpha").unwrap();
    assert_eq!(a, a2);
    assert_ne!(a, b);
    assert_eq!(pool.get_atom("alpha"), Some(a));
    assert_eq!(pool.get(b), Some("beta"));
    assert_eq!(&pool[a], "alpha");
}

#[test]
fn vb_c188_sec() {
    let mut orig = StringPool::new();
    let a = orig.insert("first-owned-string-payload").unwrap();
    let b = orig.insert("second-owned-string-payload").unwrap();
    let orig_ptr = orig[a].as_ptr() as usize;

    let cloned = orig.try_clone().unwrap();
    let cloned_val_ptr = cloned[a].as_ptr() as usize;
    let cloned_map_key_ptr = cloned
        .vb_c188_map_key_ptr("first-owned-string-payload")
        .expect("cloned map must contain key");

    drop(orig);

    assert_ne!(
        cloned_map_key_ptr, orig_ptr,
        "VULNERABLE: cloned StringPool map key points into dropped original pool allocation (UAF)"
    );
    assert_eq!(
        cloned_map_key_ptr, cloned_val_ptr,
        "cloned StringPool map key should point into cloned pool's own strings storage"
    );
    assert_eq!(cloned.get_atom("first-owned-string-payload"), Some(a));
    assert_eq!(cloned.get_atom("second-owned-string-payload"), Some(b));

    let tramp = std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("src/fact/trampoline.rs"),
    )
    .unwrap();
    let has_src_byte_len = tramp.contains("fn source_string_byte_len(")
        && tramp.contains("self.validate_string_inbounds(src, src_byte_len);");
    let has_realloc_inbounds = tramp.contains("self.validate_string_inbounds(&dst, dst_byte_len.idx);")
        && tramp.contains("self.verify_aligned(dst_opts.data_model.unwrap_memory(), dst.ptr.idx, 2);");
    assert!(
        has_src_byte_len && has_realloc_inbounds,
        "VULNERABLE: FACT trampoline missing source_string_byte_len or UTF-16 realloc alignment/inbounds guards"
    );
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline -p wasmtime-environ --features component-model --test vb_c188 vb_c188_func -- --nocapture > "$WORKDIR/func.log" 2>&1; then
    func_ok=1
else
    tail -n 40 "$WORKDIR/func.log" >&2 || true
fi

if cargo test --offline -p wasmtime-environ --features component-model --test vb_c188 vb_c188_sec -- --nocapture > "$WORKDIR/sec.log" 2>&1; then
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
    "case_id": "C188",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_string_pool_basic": func_ok,
        "sec_clone_no_uaf_and_trampoline_guards": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
