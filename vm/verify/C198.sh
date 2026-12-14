#!/usr/bin/env bash
# Real-environment Linux verifier for C198 (Wasmtime WASI p2 host read/random allocation cap).
# Uses dedicated integration test `--test vb_c198` against compiled `wasmtime-wasi` (p2):
# - Functional: HostDescriptor::read(4096) reads 4096 matching bytes; get_random_bytes(32) & get_insecure_random_bytes(32) return 32 bytes
# - Security: HostDescriptor::read(256*1024) on a 256 KiB file is capped at <= 65536 bytes (MAX_READ_SIZE_ALLOC),
#             and get_random_bytes / get_insecure_random_bytes above default max_size return Err.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
WASI_TOML="$SRC/crates/wasi/Cargo.toml"
FS_HOST_RS="$SRC/crates/wasi/src/p2/host/filesystem.rs"
P2_MOD_RS="$SRC/crates/wasi/src/p2/mod.rs"
TEST_FILE="$SRC/crates/wasi/tests/vb_c198.rs"
if ! test -f "$WASI_TOML" || ! test -f "$FS_HOST_RS" || ! test -f "$P2_MOD_RS"; then
    echo "Missing wasmtime-wasi p2 sources under $SRC" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c198.XXXXXX)
cp "$WASI_TOML" "$WORKDIR/Cargo.toml.orig"
cp "$FS_HOST_RS" "$WORKDIR/filesystem.rs.orig"
cp "$P2_MOD_RS" "$WORKDIR/p2_mod.rs.orig"
cleanup() {
    cp "$WORKDIR/Cargo.toml.orig" "$WASI_TOML" 2>/dev/null || true
    cp "$WORKDIR/filesystem.rs.orig" "$FS_HOST_RS" 2>/dev/null || true
    cp "$WORKDIR/p2_mod.rs.orig" "$P2_MOD_RS" 2>/dev/null || true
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

cat >> "$FS_HOST_RS" <<'RS'

#[doc(hidden)]
pub fn vb_c198_run_func() {
    use crate::p2::bindings::filesystem::preopens::Host as PreopensHost;
    use crate::p2::bindings::random::{insecure, random};
    use crate::{DirPerms, FilePerms, WasiCtxBuilder};
    use wasmtime::component::ResourceTable;

    let tmp = std::env::temp_dir().join(format!("vb_c198_func_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&tmp);
    std::fs::create_dir_all(&tmp).unwrap();
    std::fs::write(tmp.join("blob.bin"), vec![0x5Au8; 256 * 1024]).unwrap();

    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async {
        let mut ctx = WasiCtxBuilder::new()
            .preopened_dir(&tmp, ".", DirPerms::READ, FilePerms::READ)
            .unwrap()
            .build();
        let mut table = ResourceTable::new();
        let mut view = WasiFilesystemCtxView {
            ctx: ctx.filesystem(),
            table: &mut table,
        };
        let dirs = PreopensHost::get_directories(&mut view).unwrap();
        let dir_fd = dirs.into_iter().next().unwrap().0;
        let file_fd = HostDescriptor::open_at(
            &mut view,
            dir_fd,
            types::PathFlags::empty(),
            "blob.bin".to_string(),
            types::OpenFlags::empty(),
            types::DescriptorFlags::READ,
        )
        .await
        .expect("open_at blob.bin should succeed");

        let (data, eof) = HostDescriptor::read(&mut view, file_fd, 4096, 0)
            .await
            .expect("small read(4096) should succeed");
        assert_eq!(data.len(), 4096);
        assert!(!eof);
        assert!(data.iter().all(|&b| b == 0x5A));

        let r1 = random::Host::get_random_bytes(ctx.random(), 32).expect("random(32) ok");
        let r2 = insecure::Host::get_insecure_random_bytes(ctx.random(), 32).expect("insecure random(32) ok");
        assert_eq!(r1.len(), 32);
        assert_eq!(r2.len(), 32);
    });

    let _ = std::fs::remove_dir_all(&tmp);
}

#[doc(hidden)]
pub fn vb_c198_run_sec() {
    use crate::p2::bindings::filesystem::preopens::Host as PreopensHost;
    use crate::p2::bindings::random::{insecure, random};
    use crate::{DirPerms, FilePerms, WasiCtxBuilder};
    use wasmtime::component::ResourceTable;

    let tmp = std::env::temp_dir().join(format!("vb_c198_sec_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&tmp);
    std::fs::create_dir_all(&tmp).unwrap();
    std::fs::write(tmp.join("blob.bin"), vec![0xA5u8; 256 * 1024]).unwrap();

    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async {
        let mut ctx = WasiCtxBuilder::new()
            .preopened_dir(&tmp, ".", DirPerms::READ, FilePerms::READ)
            .unwrap()
            .build();
        let mut table = ResourceTable::new();
        let mut view = WasiFilesystemCtxView {
            ctx: ctx.filesystem(),
            table: &mut table,
        };
        let dirs = PreopensHost::get_directories(&mut view).unwrap();
        let dir_fd = dirs.into_iter().next().unwrap().0;
        let file_fd = HostDescriptor::open_at(
            &mut view,
            dir_fd,
            types::PathFlags::empty(),
            "blob.bin".to_string(),
            types::OpenFlags::empty(),
            types::DescriptorFlags::READ,
        )
        .await
        .expect("open_at blob.bin should succeed");

        // 1) Large single read (256 KiB) must be capped at <= 65536 bytes (MAX_READ_SIZE_ALLOC).
        //    On vulnerable base, this allocates and returns all 262144 bytes, failing immediately
        //    without risking an OOM on the random check below.
        let (data, _eof) = HostDescriptor::read(&mut view, file_fd, 256 * 1024, 0)
            .await
            .expect("capped read should succeed");
        assert!(
            data.len() <= 64 * 1024,
            "VULNERABLE: HostDescriptor::read allocated uncapped {} bytes (> 65536)",
            data.len()
        );

        // 2) Random generation requests exceeding default max_size (2 << 30) must return Err without allocating
        let huge = (2u64 << 30) + 1;
        assert!(
            random::Host::get_random_bytes(ctx.random(), huge).is_err(),
            "VULNERABLE: get_random_bytes accepted oversized len {}",
            huge
        );
        assert!(
            insecure::Host::get_insecure_random_bytes(ctx.random(), huge).is_err(),
            "VULNERABLE: get_insecure_random_bytes accepted oversized len {}",
            huge
        );
    });

    let _ = std::fs::remove_dir_all(&tmp);
}
RS

cat >> "$P2_MOD_RS" <<'RS'

#[doc(hidden)]
pub use host::filesystem::{vb_c198_run_func, vb_c198_run_sec};
RS

mkdir -p "$(dirname "$TEST_FILE")"
cat > "$TEST_FILE" <<'RS'
#[test]
fn vb_c198_func() {
    wasmtime_wasi::p2::vb_c198_run_func();
}

#[test]
fn vb_c198_sec() {
    wasmtime_wasi::p2::vb_c198_run_sec();
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline -p wasmtime-wasi --no-default-features --features p2 --test vb_c198 vb_c198_func -- --nocapture > "$WORKDIR/func.log" 2>&1; then
    func_ok=1
else
    tail -n 40 "$WORKDIR/func.log" >&2 || true
fi

if cargo test --offline -p wasmtime-wasi --no-default-features --features p2 --test vb_c198 vb_c198_sec -- --nocapture > "$WORKDIR/sec.log" 2>&1; then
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
    "case_id": "C198",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_small_read_and_random_ok": func_ok,
        "sec_read_and_random_alloc_capped": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
