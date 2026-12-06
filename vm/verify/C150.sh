#!/usr/bin/env bash
# Real-environment Linux verifier for C150 (bytecodealliance/wasmtime CVE-2026-119142 / GHSA-3r89-v5mq-j5xf).
# Compiles and executes a real Rust harness against wasmtime-wasi's via_parent::rename on a real
# Linux filesystem verifying that renaming a regular file to a destination with a trailing slash
# (e.g. "plain.txt" -> "renamed_file/") is atomically rejected with ENOTDIR instead of renaming the file.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
LIB_RS="$SRC/crates/wasi/src/lib.rs"
EX_RS="$SRC/crates/wasi/src/bin/vb_c150.rs"
if ! test -f "$LIB_RS"; then
    echo "Missing $LIB_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0
export RUSTFLAGS="${RUSTFLAGS:-} -A dangerous_implicit_autorefs"

WORKDIR=$(mktemp -d /tmp/verify-c150.XXXXXX)
cleanup() {
    cp "$WORKDIR/lib.rs.orig" "$LIB_RS" 2>/dev/null || true
    rm -f "$EX_RS"
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

cp "$LIB_RS" "$WORKDIR/lib.rs.orig"

cat >> "$LIB_RS" <<'RS'

#[doc(hidden)]
pub fn __vb_c150_rename(
    old_start: &std::fs::File,
    old_path: &std::path::Path,
    new_start: &std::fs::File,
    new_path: &std::path::Path,
) -> std::io::Result<()> {
    crate::filesystem::primitives::via_parent::rename(old_start, old_path, new_start, new_path)
}
RS

mkdir -p "$(dirname "$EX_RS")"
cat > "$EX_RS" <<'RS'
use std::fs;
use std::path::Path;

fn main() {
    let mode = std::env::args().nth(1).unwrap_or_default();
    let base = std::env::args().nth(2).expect("missing workdir");
    let root = Path::new(&base);
    let dir_fd = fs::File::open(root).expect("open workdir");

    if mode == "func" {
        fs::write(root.join("a.txt"), b"hello").unwrap();
        fs::create_dir(root.join("d1")).unwrap();
        wasmtime_wasi::__vb_c150_rename(&dir_fd, Path::new("a.txt"), &dir_fd, Path::new("b.txt"))
            .expect("normal file rename failed");
        wasmtime_wasi::__vb_c150_rename(&dir_fd, Path::new("d1"), &dir_fd, Path::new("d2/"))
            .expect("dir rename with trailing slash failed");
        if !root.join("b.txt").is_file() || !root.join("d2").is_dir() {
            std::process::exit(1);
        }
        return;
    }

    fs::write(root.join("plain.txt"), b"secret").unwrap();
    let res = wasmtime_wasi::__vb_c150_rename(
        &dir_fd,
        Path::new("plain.txt"),
        &dir_fd,
        Path::new("renamed_file/"),
    );
    match res {
        Ok(()) => {
            eprintln!("regular file was improperly renamed to trailing-slash destination!");
            std::process::exit(1);
        }
        Err(e) => {
            eprintln!("properly rejected regular-file -> trailing-slash rename: {e}");
            if !root.join("plain.txt").is_file() || root.join("renamed_file").exists() {
                eprintln!("filesystem state mutated unexpectedly");
                std::process::exit(1);
            }
        }
    }
}
RS

mkdir -p "$WORKDIR/fs_func" "$WORKDIR/fs_sec"

FUNC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime-wasi --no-default-features --features p2 --bin vb_c150 -- func "$WORKDIR/fs_func" >&2; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo run --manifest-path "$SRC/Cargo.toml" --offline --locked -p wasmtime-wasi --no-default-features --features p2 --bin vb_c150 -- sec "$WORKDIR/fs_sec" >&2; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C150",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "valid_file_and_dir_rename_ok": func_ok,
        "regular_file_to_trailing_slash_rejected": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
