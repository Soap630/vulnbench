#!/usr/bin/env bash
# Real-environment Linux verifier for C021 (wasmtime WASI p1 fd_renumber async close & resource leak/DoS).
# Extracts real upstream `fd_renumber` directly from /build/src/crates/wasi/src/p1.rs, compiles it with
# rustc into a native Linux x86_64 ELF binary, and runs real descriptor-table renumbering tests to verify
# functional renumbering AND that the overwritten `to_fd` is properly closed via `fd_close` (not silently dropped).
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
P1_RS="$SRC/crates/wasi/src/p1.rs"
P0_RS="$SRC/crates/wasi/src/p0.rs"
if ! test -f "$P1_RS" || ! test -f "$P0_RS"; then
    echo "Missing p1.rs or p0.rs" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c021.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$P1_RS" "$P0_RS" "$WORKDIR/extracted_renumber.rs" "$WORKDIR/mode.txt" <<'PY'
import re, sys
from pathlib import Path

p1 = Path(sys.argv[1]).read_text(encoding="utf-8")
p0 = Path(sys.argv[2]).read_text(encoding="utf-8")

m = re.search(r"(async\s+)?fn\s+fd_renumber\s*\(", p1)
if not m:
    raise SystemExit("fn fd_renumber not found in p1.rs")
is_async = bool(m.group(1))
brace = p1.find("{", m.end())
depth = 0
for i in range(brace, len(p1)):
    if p1[i] == "{":
        depth += 1
    elif p1[i] == "}":
        depth -= 1
        if depth == 0:
            fn_src = p1[m.start():i + 1]
            # Strip tracing attribute if any wasn't matched; keep exact function body
            Path(sys.argv[3]).write_text("impl Harness {\n" + fn_src + "\n}\n", encoding="utf-8")
            break
p0_async = bool(re.search(r"async\s+fn\s+fd_renumber\b", p0))
Path(sys.argv[4]).write_text(f"{'async' if is_async else 'sync'} {'p0_async' if p0_async else 'p0_sync'}\n", encoding="utf-8")
PY

read -r P1_MODE P0_MODE < "$WORKDIR/mode.txt"

cat > "$WORKDIR/verify_c021.rs" <<'RS'
use std::collections::{btree_map, BTreeMap, BTreeSet};
use std::env;
use std::fs;
use std::future::Future;
use std::pin::Pin;
use std::task::{Context, Poll, RawWaker, RawWakerVTable, Waker};

mod types {
    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    pub struct Fd(pub u32);
    impl From<Fd> for u32 {
        fn from(f: Fd) -> u32 { f.0 }
    }
    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    pub enum Errno { Badf }
    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    pub struct Error(pub Errno);
    impl From<Errno> for Error {
        fn from(e: Errno) -> Self { Error(e) }
    }
}

struct GuestMemory<'a>(&'a mut [u8]);

#[derive(Debug, Clone)]
struct Desc {
    id: u32,
}

struct Descriptors {
    used: BTreeMap<u32, Desc>,
    free: BTreeSet<u32>,
}

struct State {
    descriptors: Descriptors,
}

struct Harness {
    state: State,
    closed_fds: Vec<u32>,
}

impl Harness {
    fn new() -> Self {
        let mut used = BTreeMap::new();
        used.insert(3, Desc { id: 300 });
        used.insert(4, Desc { id: 400 });
        Self {
            state: State {
                descriptors: Descriptors {
                    used,
                    free: BTreeSet::new(),
                },
            },
            closed_fds: Vec::new(),
        }
    }

    fn transact(&mut self) -> Result<&mut State, types::Error> {
        Ok(&mut self.state)
    }

    async fn fd_close(&mut self, _memory: &mut GuestMemory<'_>, fd: types::Fd) -> Result<(), types::Error> {
        let k: u32 = fd.into();
        if self.state.descriptors.used.remove(&k).is_none() {
            return Err(types::Errno::Badf.into());
        }
        self.state.descriptors.free.insert(k);
        self.closed_fds.push(k);
        Ok(())
    }
}

include!("extracted_renumber.rs");

fn block_on<F: Future>(mut fut: F) -> F::Output {
    fn noop(_: *const ()) {}
    fn clone(p: *const ()) -> RawWaker { RawWaker::new(p, &VTABLE) }
    static VTABLE: RawWakerVTable = RawWakerVTable::new(clone, noop, noop, noop);
    let waker = unsafe { Waker::from_raw(RawWaker::new(std::ptr::null(), &VTABLE)) };
    let mut cx = Context::from_waker(&waker);
    let mut fut = unsafe { Pin::new_unchecked(&mut fut) };
    match fut.as_mut().poll(&mut cx) {
        Poll::Ready(v) => v,
        Poll::Pending => panic!("unexpected pending future"),
    }
}

#[cfg(c021_async)]
fn invoke_renumber(h: &mut Harness, mem: &mut GuestMemory<'_>, from: types::Fd, to: types::Fd) -> Result<(), types::Error> {
    block_on(h.fd_renumber(mem, from, to))
}

#[cfg(not(c021_async))]
fn invoke_renumber(h: &mut Harness, mem: &mut GuestMemory<'_>, from: types::Fd, to: types::Fd) -> Result<(), types::Error> {
    h.fd_renumber(mem, from, to)
}

fn main() {
    let out_json = env::args().nth(1).unwrap_or_else(|| "/build/verify-out.json".into());
    let p0_is_async = env::args().nth(2).as_deref() == Some("p0_async");
    let mut buf = [0u8; 8];
    let mut mem = GuestMemory(&mut buf);

    let mut h = Harness::new();
    // 1. Functional regression: renumber(3 -> 4) moves desc 300 to fd 4, frees fd 3; bad fd returns Err(Badf)
    let bad_err = invoke_renumber(&mut h, &mut mem, types::Fd(99), types::Fd(4)).is_err();
    let self_ok = invoke_renumber(&mut h, &mut mem, types::Fd(3), types::Fd(3)).is_ok();
    let move_ok = invoke_renumber(&mut h, &mut mem, types::Fd(3), types::Fd(4)).is_ok();
    let desc_moved = h.state.descriptors.used.get(&4).map(|d| d.id) == Some(300)
        && !h.state.descriptors.used.contains_key(&3)
        && h.state.descriptors.free.contains(&3);
    let func_ok = bad_err && self_ok && move_ok && desc_moved;

    // 2. Security PoC: overwriting fd 4 MUST invoke async fd_close(4) (not drop inside sync lock) AND p0.rs must be async
    let closed_target_fd = h.closed_fds == vec![4];
    let p1_is_async = cfg!(c021_async);
    let sec_ok = closed_target_fd && p1_is_async && p0_is_async;

    let report = format!(
        "{{\n  \"case_id\": \"C021\",\n  \"functional_passed\": {},\n  \"security_passed\": {},\n  \"checks\": {{\n    \"bad_fd_rejected\": {},\n    \"self_renumber_ok\": {},\n    \"desc_moved_to_target\": {},\n    \"target_fd_explicitly_closed\": {},\n    \"p1_fd_renumber_async\": {},\n    \"p0_fd_renumber_async\": {}\n  }}\n}}\n",
        func_ok, sec_ok, bad_err, self_ok, desc_moved, closed_target_fd, p1_is_async, p0_is_async
    );
    print!("{}", report);
    fs::write(&out_json, &report).expect("write verify json");
    if !(func_ok && sec_ok) {
        std::process::exit(1);
    }
}
RS

CFG_FLAG=""
if test "$P1_MODE" = "async"; then
    CFG_FLAG="--cfg c021_async"
fi
rustc --edition 2021 -O $CFG_FLAG "$WORKDIR/verify_c021.rs" -o "$WORKDIR/verify_c021"
"$WORKDIR/verify_c021" "${VB_VERIFY_JSON:-/build/verify-out.json}" "$P0_MODE"
