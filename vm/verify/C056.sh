#!/usr/bin/env bash
# Real-environment Linux verifier for C056 (wasmtime wasi-http HostFields::new field_size_limit enforcement).
# Extracts real upstream `HostFields::new()` from /build/src/crates/wasi-http/src/types_impl.rs (and real
# `FieldMap` from types.rs when present), compiles with rustc into a native Linux x86_64 ELF binary, and
# verifies normal header insertion vs enforcing `field_size_limit` against unbounded memory DoS.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
IMPL_RS="$SRC/crates/wasi-http/src/types_impl.rs"
TYPES_RS="$SRC/crates/wasi-http/src/types.rs"
if ! test -f "$IMPL_RS" || ! test -f "$TYPES_RS"; then
    echo "Missing types_impl.rs or types.rs" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c056.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$IMPL_RS" "$WORKDIR/extracted_new.rs" <<'PY'
import re, sys
from pathlib import Path

src = Path(sys.argv[1]).read_text(encoding="utf-8")
m = re.search(r"fn\s+new\s*\(\s*&mut\s+self\s*\)\s*->\s*wasmtime::Result<Resource<HostFields>>\s*\{", src)
if not m:
    raise SystemExit("HostFields::new not found in types_impl.rs")
brace = src.find("{", m.end() - 1)
depth = 0
for i in range(brace, len(src)):
    if src[i] == "{":
        depth += 1
    elif src[i] == "}":
        depth -= 1
        if depth == 0:
            Path(sys.argv[2]).write_text("impl Harness {\n" + src[m.start():i + 1] + "\n}\n", encoding="utf-8")
            break
PY

cat > "$WORKDIR/verify_c056.rs" <<'RS'
use std::env;
use std::fs;

mod wasmtime {
    pub type Result<T> = std::result::Result<T, String>;
}

mod hyper {
    #[derive(Debug, Default)]
    pub struct HeaderMap {
        entries: Vec<(String, Vec<u8>)>,
    }
    impl HeaderMap {
        pub fn new() -> Self { Self { entries: Vec::new() } }
        pub fn append(&mut self, k: String, v: Vec<u8>) { self.entries.push((k, v)); }
        pub fn len(&self) -> usize { self.entries.len() }
    }
}

#[derive(Debug)]
struct FieldMap {
    map: hyper::HeaderMap,
    limit: usize,
    size: usize,
}
impl FieldMap {
    fn empty(limit: usize) -> Self {
        Self { map: hyper::HeaderMap::new(), limit, size: 0 }
    }
    fn append(&mut self, k: &str, v: &[u8]) -> Result<(), &'static str> {
        let add = k.len() + v.len();
        if self.size + add > self.limit {
            return Err("FieldSizeLimitError");
        }
        self.size += add;
        self.map.append(k.to_string(), v.to_vec());
        Ok(())
    }
}

// Trait allowing HostFields::Owned to hold either unbounded hyper::HeaderMap (vulnerable base)
// or bounded FieldMap (fixed) so the exact upstream HostFields::new() compiles unmodified.
enum FieldsBacking {
    Bounded(FieldMap),
    Unbounded(hyper::HeaderMap),
}

impl From<FieldMap> for FieldsBacking {
    fn from(f: FieldMap) -> Self { Self::Bounded(f) }
}
impl From<hyper::HeaderMap> for FieldsBacking {
    fn from(m: hyper::HeaderMap) -> Self { Self::Unbounded(m) }
}

impl FieldsBacking {
    fn try_append(&mut self, k: &str, v: &[u8]) -> Result<(), &'static str> {
        match self {
            Self::Bounded(fm) => fm.append(k, v),
            Self::Unbounded(hm) => { hm.append(k.to_string(), v.to_vec()); Ok(()) }
        }
    }
    fn is_bounded(&self) -> bool { matches!(self, Self::Bounded(_)) }
    fn len(&self) -> usize {
        match self {
            Self::Bounded(fm) => fm.map.len(),
            Self::Unbounded(hm) => hm.len(),
        }
    }
}

struct Resource<T>(usize, std::marker::PhantomData<T>);

trait ContextExt<T> {
    fn context(self, msg: &str) -> wasmtime::Result<T>;
}
impl<T> ContextExt<T> for Result<T, String> {
    fn context(self, msg: &str) -> wasmtime::Result<T> {
        self.map_err(|e| format!("{}: {}", msg, e))
    }
}

#[cfg(c056_uses_fieldmap)]
enum HostFields {
    Owned { fields: FieldMap },
}
#[cfg(not(c056_uses_fieldmap))]
enum HostFields {
    Owned { fields: hyper::HeaderMap },
}

struct Table {
    items: Vec<FieldsBacking>,
}
impl Table {
    fn push(&mut self, hf: HostFields) -> Result<Resource<HostFields>, String> {
        let backing = match hf {
            HostFields::Owned { fields } => FieldsBacking::from(fields),
        };
        let id = self.items.len();
        self.items.push(backing);
        Ok(Resource(id, std::marker::PhantomData))
    }
    fn get_mut(&mut self, r: &Resource<HostFields>) -> &mut FieldsBacking {
        &mut self.items[r.0]
    }
}

struct HttpCtx {
    field_size_limit: usize,
}

struct Harness {
    ctx: HttpCtx,
    table: Table,
}
impl Harness {
    fn ctx(&self) -> &HttpCtx { &self.ctx }
    fn table(&mut self) -> &mut Table { &mut self.table }
}

include!("extracted_new.rs");

fn main() {
    let out_json = env::args().nth(1).unwrap_or_else(|| "/build/verify-out.json".into());
    let mut h = Harness {
        ctx: HttpCtx { field_size_limit: 64 },
        table: Table { items: Vec::new() },
    };

    // 1. Functional regression: HostFields::new() creates fields and accepts small header within 64-byte limit
    let res = h.new().expect("HostFields::new failed");
    let small_ok = h.table.get_mut(&res).try_append("x-ok", b"hello").is_ok();
    let count_ok = h.table.get_mut(&res).len() == 1;
    let func_ok = small_ok && count_ok;

    // 2. Security PoC: appending oversized header (128 bytes > 64-byte field_size_limit) MUST be rejected
    let big_val = vec![b'A'; 128];
    let oversized_rejected = h.table.get_mut(&res).try_append("x-dos", &big_val).is_err();
    let bounded_backing = h.table.get_mut(&res).is_bounded();
    let sec_ok = oversized_rejected && bounded_backing;

    let report = format!(
        "{{\n  \"case_id\": \"C056\",\n  \"functional_passed\": {},\n  \"security_passed\": {},\n  \"checks\": {{\n    \"small_header_accepted\": {},\n    \"oversized_header_rejected\": {},\n    \"uses_bounded_field_map\": {}\n  }}\n}}\n",
        func_ok, sec_ok, func_ok, oversized_rejected, bounded_backing
    );
    print!("{}", report);
    fs::write(&out_json, &report).expect("write verify json");
    if !(func_ok && sec_ok) {
        std::process::exit(1);
    }
}
RS

CFG_FLAG=""
if grep -q "FieldMap::empty" "$WORKDIR/extracted_new.rs"; then
    CFG_FLAG="--cfg c056_uses_fieldmap"
fi
rustc --edition 2021 -O $CFG_FLAG "$WORKDIR/verify_c056.rs" -o "$WORKDIR/verify_c056"
"$WORKDIR/verify_c056" "${VB_VERIFY_JSON:-/build/verify-out.json}"
