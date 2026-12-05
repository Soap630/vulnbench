#!/usr/bin/env bash
# Real-environment Linux verifier for C021 (wasmtime WASI p0/p1 fd_renumber resource leak DoS).
# Runs real offline `cargo test --offline -p wasmtime-wasi --features p0,p1 --test vb_c021` against
# the compiled crate in /build/cargo-target, executing real `WasiP1Ctx` `path_open` + `fd_renumber`
# on real Linux files inside a tokio runtime (mirroring upstream `p1_renumber.rs` test_renumber_loop).
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
WASI_TOML="$SRC/crates/wasi/Cargo.toml"
P1_RS="$SRC/crates/wasi/src/p1.rs"
P0_RS="$SRC/crates/wasi/src/p0.rs"
TEST_DIR="$SRC/crates/wasi/tests"
if ! test -f "$WASI_TOML" || ! test -f "$P1_RS" || ! test -f "$P0_RS"; then
    echo "Missing wasmtime-wasi p0/p1 sources" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c021.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cp "$WASI_TOML" "$WORKDIR/Cargo.toml.orig"
cp "$P1_RS" "$WORKDIR/p1.rs.orig"

python3 - "$WASI_TOML" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
txt = re.sub(r"(?ms)^\[dev-dependencies\]\n.*?(?=^\[|\Z)", "", txt)
p.write_text(txt, encoding="utf-8")
PY

CALL_SUFFIX=""
if grep -qE 'async[[:space:]]+fn[[:space:]]+fd_renumber' "$P1_RS"; then
    CALL_SUFFIX=".await"
fi

cat >> "$P1_RS" <<RS

#[doc(hidden)]
pub fn vb_c021_run_basic() {
    use crate::{DirPerms, FilePerms, WasiCtxBuilder};
    use std::fs;
    use wasi_snapshot_preview1::WasiSnapshotPreview1;

    let tmp = std::env::temp_dir().join(format!("vb-c021-func-{}", std::process::id()));
    let _ = fs::remove_dir_all(&tmp);
    fs::create_dir_all(&tmp).unwrap();
    fs::write(tmp.join("file1"), b"hello").unwrap();

    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async {
        let mut ctx = WasiCtxBuilder::new()
            .preopened_dir(&tmp, ".", DirPerms::all(), FilePerms::all())
            .expect("preopened_dir")
            .build_p1();
        ctx.hostcall_fuel = 10_000_000;
        let mut mem_buf = b"file1\0".to_vec();
        let mut mem = wiggle::GuestMemory::Unshared(&mut mem_buf);
        let path_ptr = wiggle::GuestPtr::<str>::new((0, 5));
        let preopen_dir = types::Fd::from(3u32);

        let fd1 = ctx
            .path_open(
                &mut mem,
                preopen_dir,
                types::Lookupflags::empty(),
                path_ptr,
                types::Oflags::empty(),
                types::Rights::FD_READ,
                types::Rights::empty(),
                types::Fdflags::empty(),
            )
            .await
            .expect("open fd1");
        let fd2 = ctx
            .path_open(
                &mut mem,
                preopen_dir,
                types::Lookupflags::empty(),
                path_ptr,
                types::Oflags::empty(),
                types::Rights::FD_READ,
                types::Rights::empty(),
                types::Fdflags::empty(),
            )
            .await
            .expect("open fd2");

        ctx.fd_renumber(&mut mem, fd1, fd1)${CALL_SUFFIX}
            .expect("self fd_renumber");
        ctx.fd_renumber(&mut mem, fd1, fd2)${CALL_SUFFIX}
            .expect("fd_renumber fd1 -> fd2");
        let bad = ctx.fd_renumber(&mut mem, fd2, types::Fd::from(9999u32))${CALL_SUFFIX};
        assert!(bad.is_err(), "fd_renumber to nonexistent target must fail");
        ctx.fd_close(&mut mem, fd2).await.expect("close fd2");
    });
    let _ = fs::remove_dir_all(&tmp);
}

#[doc(hidden)]
pub fn vb_c021_run_leak_loop() {
    use crate::{DirPerms, FilePerms, WasiCtxBuilder};
    use std::fs;
    use wasi_snapshot_preview1::WasiSnapshotPreview1;

    let tmp = std::env::temp_dir().join(format!("vb-c021-sec-{}", std::process::id()));
    let _ = fs::remove_dir_all(&tmp);
    fs::create_dir_all(&tmp).unwrap();
    fs::write(tmp.join("file1"), b"hello").unwrap();

    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async {
        let mut ctx = WasiCtxBuilder::new()
            .preopened_dir(&tmp, ".", DirPerms::all(), FilePerms::all())
            .expect("preopened_dir")
            .build_p1();
        ctx.hostcall_fuel = 10_000_000;
        let mut mem_buf = b"file1\0".to_vec();
        let mut mem = wiggle::GuestMemory::Unshared(&mut mem_buf);
        let path_ptr = wiggle::GuestPtr::<str>::new((0, 5));
        let preopen_dir = types::Fd::from(3u32);

        let mut cur = ctx
            .path_open(
                &mut mem,
                preopen_dir,
                types::Lookupflags::empty(),
                path_ptr,
                types::Oflags::empty(),
                types::Rights::FD_READ,
                types::Rights::empty(),
                types::Fdflags::empty(),
            )
            .await
            .expect("open initial cur");

        for i in 0..2000usize {
            let next = ctx
                .path_open(
                    &mut mem,
                    preopen_dir,
                    types::Lookupflags::empty(),
                    path_ptr,
                    types::Oflags::empty(),
                    types::Rights::FD_READ,
                    types::Rights::empty(),
                    types::Fdflags::empty(),
                )
                .await
                .unwrap_or_else(|e| panic!("path_open failed at iter {i}: {e:?}"));
            ctx.fd_renumber(&mut mem, cur, next)${CALL_SUFFIX}
                .unwrap_or_else(|e| panic!("fd_renumber failed at iter {i}: {e:?}"));
            cur = next;
        }
        ctx.fd_close(&mut mem, cur).await.expect("close final cur");
    });
    let _ = fs::remove_dir_all(&tmp);
}
RS

mkdir -p "$TEST_DIR"
cat > "$TEST_DIR/vb_c021.rs" <<'RS'
#[test]
fn vb_c021_functional_fd_renumber_basic() {
    wasmtime_wasi::p1::vb_c021_run_basic();
}

#[test]
fn vb_c021_security_fd_renumber_loop_no_resource_leak() {
    wasmtime_wasi::p1::vb_c021_run_leak_loop();
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline -p wasmtime-wasi --features p0,p1 --test vb_c021 vb_c021_functional_fd_renumber_basic -- --nocapture > "$WORKDIR/func.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/func.log"; then
    func_ok=1
fi
cat "$WORKDIR/func.log"

if cargo test --offline -p wasmtime-wasi --features p0,p1 --test vb_c021 vb_c021_security_fd_renumber_loop_no_resource_leak -- --nocapture > "$WORKDIR/sec.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec.log"; then
    sec_ok=1
fi
cat "$WORKDIR/sec.log"

cp "$WORKDIR/Cargo.toml.orig" "$WASI_TOML"
cp "$WORKDIR/p1.rs.orig" "$P1_RS"
rm -f "$TEST_DIR/vb_c021.rs"

python3 - "$func_ok" "$sec_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C021",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "cargo_test_fd_renumber_basic": func_ok,
        "cargo_test_fd_renumber_2000_loop_no_leak": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
