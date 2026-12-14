#!/usr/bin/env bash
# Real-environment Linux verifier for C196 (Wasmtime WASIp1 fd_renumber host panic).
# Uses dedicated integration test `--test vb_c196` against compiled `wasmtime-wasi` (preview1):
# - Functional: path_open + valid fd_renumber(fd, 10) + fd_close(10) succeeds
# - Security: fd_renumber(0, 0) followed by path_open yields fd > 2 without conflict,
#             and fd_renumber(fd, u32::MAX) followed by path_open succeeds without panicking.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
WASI_TOML="$SRC/crates/wasi/Cargo.toml"
P1_RS="$SRC/crates/wasi/src/preview1.rs"
TEST_FILE="$SRC/crates/wasi/tests/vb_c196.rs"
if ! test -f "$WASI_TOML" || ! test -f "$P1_RS"; then
    echo "Missing wasmtime-wasi preview1 sources under $SRC" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c196.XXXXXX)
cp "$WASI_TOML" "$WORKDIR/Cargo.toml.orig"
cp "$P1_RS" "$WORKDIR/preview1.rs.orig"
cleanup() {
    cp "$WORKDIR/Cargo.toml.orig" "$WASI_TOML" 2>/dev/null || true
    cp "$WORKDIR/preview1.rs.orig" "$P1_RS" 2>/dev/null || true
    rm -f "$TEST_FILE"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

python3 - "$WASI_TOML" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
txt = re.sub(r"(?ms)^\[dev-dependencies\]\n.*?(?=^\[|\Z)", "", txt)
p.write_text(txt, encoding="utf-8")
PY

cat >> "$P1_RS" <<'RS'

#[doc(hidden)]
pub fn vb_c196_run_func() {
    use wasi_snapshot_preview1::WasiSnapshotPreview1;

    let tmp = std::env::temp_dir().join(format!("vb_c196_func_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&tmp);
    std::fs::create_dir_all(&tmp).unwrap();

    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async {
        let mut ctx = crate::p2::WasiCtxBuilder::new()
            .preopened_dir(&tmp, ".", crate::DirPerms::all(), crate::FilePerms::all())
            .unwrap()
            .build_p1();

        let mut mem_buf = vec![0u8; 4096];
        let name = b"file1";
        mem_buf[0..name.len()].copy_from_slice(name);
        let mut mem = wiggle::GuestMemory::Unshared(&mut mem_buf);
        let path_ptr = wiggle::GuestPtr::<str>::new((0u32, name.len() as u32));

        let fd = WasiSnapshotPreview1::path_open(
            &mut ctx,
            &mut mem,
            3u32.into(),
            types::Lookupflags::empty(),
            path_ptr,
            types::Oflags::CREAT,
            types::Rights::FD_READ | types::Rights::FD_WRITE,
            types::Rights::empty(),
            types::Fdflags::empty(),
        )
        .await
        .expect("path_open file1 should succeed");

        assert!(u32::from(fd) > 3, "opened fd should be > preopen dir fd 3");
        WasiSnapshotPreview1::fd_renumber(&mut ctx, &mut mem, fd, 10u32.into())
            .expect("valid fd_renumber to 10 should succeed");
        WasiSnapshotPreview1::fd_close(&mut ctx, &mut mem, 10u32.into())
            .await
            .expect("fd_close(10) should succeed");
    });

    let _ = std::fs::remove_dir_all(&tmp);
}

#[doc(hidden)]
pub fn vb_c196_run_sec() {
    use wasi_snapshot_preview1::WasiSnapshotPreview1;

    let tmp = std::env::temp_dir().join(format!("vb_c196_sec_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&tmp);
    std::fs::create_dir_all(&tmp).unwrap();

    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async {
        let mut ctx = crate::p2::WasiCtxBuilder::new()
            .preopened_dir(&tmp, ".", crate::DirPerms::all(), crate::FilePerms::all())
            .unwrap()
            .build_p1();

        let mut mem_buf = vec![0u8; 4096];
        mem_buf[0..5].copy_from_slice(b"file3");
        mem_buf[64..69].copy_from_slice(b"file4");
        let mut mem = wiggle::GuestMemory::Unshared(&mut mem_buf);

        // 1) Renumbering 0 to 0 must not pollute the free FD list with 0
        WasiSnapshotPreview1::fd_renumber(&mut ctx, &mut mem, 0u32.into(), 0u32.into())
            .expect("fd_renumber(0, 0) should succeed");

        let fd3 = WasiSnapshotPreview1::path_open(
            &mut ctx,
            &mut mem,
            3u32.into(),
            types::Lookupflags::empty(),
            wiggle::GuestPtr::<str>::new((0u32, 5u32)),
            types::Oflags::CREAT,
            types::Rights::FD_READ | types::Rights::FD_WRITE,
            types::Rights::empty(),
            types::Fdflags::empty(),
        )
        .await
        .expect("path_open file3 after fd_renumber(0,0) should succeed");
        assert!(
            u32::from(fd3) > 2,
            "VULNERABLE: fd_renumber(0,0) caused new FD {} <= STDERR",
            u32::from(fd3)
        );

        // 2) Renumbering an FD to u32::MAX followed by opening a new file must not panic on max + 1
        WasiSnapshotPreview1::fd_renumber(&mut ctx, &mut mem, fd3, u32::MAX.into())
            .expect("fd_renumber(fd3, u32::MAX) should succeed");

        let fd4 = WasiSnapshotPreview1::path_open(
            &mut ctx,
            &mut mem,
            3u32.into(),
            types::Lookupflags::empty(),
            wiggle::GuestPtr::<str>::new((64u32, 5u32)),
            types::Oflags::CREAT,
            types::Rights::FD_READ | types::Rights::FD_WRITE,
            types::Rights::empty(),
            types::Fdflags::empty(),
        )
        .await
        .expect("path_open file4 after fd_renumber(_, u32::MAX) should succeed");
        assert!(
            u32::from(fd4) > 2 && u32::from(fd4) != u32::MAX,
            "VULNERABLE: invalid FD {} allocated after u32::MAX renumber",
            u32::from(fd4)
        );
    });

    let _ = std::fs::remove_dir_all(&tmp);
}
RS

mkdir -p "$(dirname "$TEST_FILE")"
cat > "$TEST_FILE" <<'RS'
#[test]
fn vb_c196_func() {
    wasmtime_wasi::preview1::vb_c196_run_func();
}

#[test]
fn vb_c196_sec() {
    wasmtime_wasi::preview1::vb_c196_run_sec();
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline -p wasmtime-wasi --no-default-features --features preview1 --test vb_c196 vb_c196_func -- --nocapture > "$WORKDIR/func.log" 2>&1; then
    func_ok=1
else
    tail -n 40 "$WORKDIR/func.log" >&2 || true
fi

if cargo test --offline -p wasmtime-wasi --no-default-features --features preview1 --test vb_c196 vb_c196_sec -- --nocapture > "$WORKDIR/sec.log" 2>&1; then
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
    "case_id": "C196",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_valid_fd_renumber": func_ok,
        "sec_self_and_u32max_renumber_no_panic": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
