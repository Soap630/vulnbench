#!/usr/bin/env bash
# Real-environment Linux verifier for C107 (wasmtime WASI link_at/rename_at cross-permission escalation).
# Runs real offline `cargo test --offline -p wasmtime-wasi --test vb_c107` against the compiled crate in
# /build/cargo-target, executing real `Dir::link_at` and `Dir::rename_at` on real cap-std directories
# backed by the Linux filesystem inside a real tokio runtime.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
WASI_TOML="$SRC/crates/wasi/Cargo.toml"
FS_RS="$SRC/crates/wasi/src/filesystem.rs"
LIB_RS="$SRC/crates/wasi/src/lib.rs"
TEST_DIR="$SRC/crates/wasi/tests"
if ! test -f "$WASI_TOML" || ! test -f "$FS_RS" || ! test -f "$LIB_RS"; then
    echo "Missing wasmtime-wasi filesystem sources" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c107.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cp "$WASI_TOML" "$WORKDIR/Cargo.toml.orig"
cp "$FS_RS" "$WORKDIR/filesystem.rs.orig"
cp "$LIB_RS" "$WORKDIR/lib.rs.orig"

python3 - "$WASI_TOML" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
txt = re.sub(r"(?ms)^\[dev-dependencies\]\n.*?(?=^\[|\Z)", "", txt)
p.write_text(txt, encoding="utf-8")
PY

cat >> "$FS_RS" <<'RS'

pub(crate) fn vb_c107_run_functional() {
    use std::fs;
    let tmp = std::env::temp_dir().join(format!("vb-c107-func-{}", std::process::id()));
    let _ = fs::remove_dir_all(&tmp);
    fs::create_dir_all(&tmp).unwrap();
    fs::write(tmp.join("src.txt"), b"hello-wasi").unwrap();

    let cap1 = cap_std::fs::Dir::open_ambient_dir(&tmp, cap_std::ambient_authority()).unwrap();
    let cap2 = cap_std::fs::Dir::open_ambient_dir(&tmp, cap_std::ambient_authority()).unwrap();
    let d1 = Dir::new(cap1, DirPerms::all(), FilePerms::all(), OpenMode::READ | OpenMode::WRITE, true);
    let d2 = Dir::new(cap2, DirPerms::all(), FilePerms::all(), OpenMode::READ | OpenMode::WRITE, true);

    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async {
        assert!(
            d1.link_at(PathFlags::empty(), "src.txt".into(), &d2, "linked.txt".into())
                .await
                .is_ok(),
            "link_at between matching perms must succeed"
        );
        assert!(tmp.join("linked.txt").exists());

        assert!(
            d1.rename_at("linked.txt".into(), &d2, "renamed.txt".into())
                .await
                .is_ok(),
            "rename_at between matching perms must succeed"
        );
        assert!(!tmp.join("linked.txt").exists());
        assert!(tmp.join("renamed.txt").exists());
    });
    let _ = fs::remove_dir_all(&tmp);
}

pub(crate) fn vb_c107_run_security() {
    use std::fs;
    let tmp = std::env::temp_dir().join(format!("vb-c107-sec-{}", std::process::id()));
    let _ = fs::remove_dir_all(&tmp);
    fs::create_dir_all(&tmp).unwrap();
    fs::write(tmp.join("secret.txt"), b"readonly-data").unwrap();

    let cap_ro = cap_std::fs::Dir::open_ambient_dir(&tmp, cap_std::ambient_authority()).unwrap();
    let cap_rw = cap_std::fs::Dir::open_ambient_dir(&tmp, cap_std::ambient_authority()).unwrap();
    let ro_files_dir = Dir::new(cap_ro, DirPerms::all(), FilePerms::READ, OpenMode::READ, true);
    let rw_files_dir = Dir::new(cap_rw, DirPerms::all(), FilePerms::all(), OpenMode::READ | OpenMode::WRITE, true);

    let rt = tokio::runtime::Runtime::new().unwrap();
    rt.block_on(async {
        let link_res = ro_files_dir
            .link_at(PathFlags::empty(), "secret.txt".into(), &rw_files_dir, "esc_link.txt".into())
            .await;
        assert!(
            matches!(link_res, Err(ErrorCode::NotPermitted)),
            "link_at across mismatched file_perms must return NotPermitted"
        );
        assert!(!tmp.join("esc_link.txt").exists(), "escalated hardlink should not exist");

        let ren_res = ro_files_dir
            .rename_at("secret.txt".into(), &rw_files_dir, "esc_rename.txt".into())
            .await;
        assert!(
            matches!(ren_res, Err(ErrorCode::NotPermitted)),
            "rename_at across mismatched file_perms must return NotPermitted"
        );
        assert!(!tmp.join("esc_rename.txt").exists(), "escalated rename should not exist");
    });
    let _ = fs::remove_dir_all(&tmp);
}
RS

cat >> "$LIB_RS" <<'RS'

#[doc(hidden)]
pub fn vb_c107_run_functional() {
    crate::filesystem::vb_c107_run_functional();
}

#[doc(hidden)]
pub fn vb_c107_run_security() {
    crate::filesystem::vb_c107_run_security();
}
RS

mkdir -p "$TEST_DIR"
cat > "$TEST_DIR/vb_c107.rs" <<'RS'
#[test]
fn vb_c107_functional_same_perms_link_and_rename() {
    wasmtime_wasi::vb_c107_run_functional();
}

#[test]
fn vb_c107_security_mismatched_perms_rejected() {
    wasmtime_wasi::vb_c107_run_security();
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline -p wasmtime-wasi --test vb_c107 vb_c107_functional_same_perms_link_and_rename -- --nocapture > "$WORKDIR/func.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/func.log"; then
    func_ok=1
fi
cat "$WORKDIR/func.log"

if cargo test --offline -p wasmtime-wasi --test vb_c107 vb_c107_security_mismatched_perms_rejected -- --nocapture > "$WORKDIR/sec.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec.log"; then
    sec_ok=1
fi
cat "$WORKDIR/sec.log"

cp "$WORKDIR/Cargo.toml.orig" "$WASI_TOML"
cp "$WORKDIR/filesystem.rs.orig" "$FS_RS"
cp "$WORKDIR/lib.rs.orig" "$LIB_RS"
rm -f "$TEST_DIR/vb_c107.rs"

python3 - "$func_ok" "$sec_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C107",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "cargo_test_same_perms_link_rename": func_ok,
        "cargo_test_mismatched_perms_rejected": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
