#!/usr/bin/env bash
# Real-environment Linux verifier for C122 (bytecodealliance/cap-std GHSA-hp8f-xmx4-4qrg).
# Compiles and executes real Rust tests inside cap-primitives calling manually::open
# on real Linux symlinks with trailing slashes (hidden/ -> ../outside).
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
TARGET_RS="$SRC/cap-primitives/src/fs/manually/open.rs"
if ! test -f "$TARGET_RS"; then
    echo "Missing $TARGET_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c122.XXXXXX)
trap 'cp "$WORKDIR/open.rs.orig" "$TARGET_RS" 2>/dev/null || true; rm -rf "$WORKDIR"' EXIT

cp "$TARGET_RS" "$WORKDIR/open.rs.orig"
cat >> "$TARGET_RS" <<'RS'

#[cfg(test)]
mod vb_c122_verify {
    use super::*;
    use std::fs;
    use std::os::unix::fs::symlink;
    use std::path::Path;

    fn make_test_env(tag: &str) -> (std::path::PathBuf, fs::File) {
        let base = std::env::temp_dir().join(format!("vb-c122-{}-{}", tag, std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(base.join("sandbox").join("sub")).unwrap();
        fs::create_dir_all(base.join("outside")).unwrap();
        fs::write(base.join("sandbox").join("sub").join("ok.txt"), b"ok").unwrap();
        fs::write(base.join("outside").join("secret.txt"), b"secret").unwrap();
        symlink("../outside", base.join("sandbox").join("hidden")).unwrap();
        let dir = fs::File::open(base.join("sandbox")).unwrap();
        (base, dir)
    }

    #[test]
    fn vb_c122_functional_subdir_trailing_slash() {
        let (base, dir) = make_test_env("func");
        let mut opts = OpenOptions::new();
        opts.read(true);
        let f = open(&dir, Path::new("sub/ok.txt"), &opts);
        let d = open(&dir, Path::new("sub/"), &dir_options());
        let _ = fs::remove_dir_all(&base);
        assert!(f.is_ok(), "normal file open inside sandbox failed: {f:?}");
        assert!(d.is_ok(), "normal dir with trailing slash failed: {d:?}");
    }

    #[test]
    fn vb_c122_security_trailing_slash_symlink_escape() {
        let (base, dir) = make_test_env("sec");
        let res = open(&dir, Path::new("hidden/"), &dir_options());
        let _ = fs::remove_dir_all(&base);
        assert!(
            res.is_err(),
            "VULNERABLE: manually::open followed escaping symlink with trailing slash hidden/: {res:?}"
        );
    }
}
RS

FUNC_OK=false
if cargo test --manifest-path "$SRC/Cargo.toml" --offline --locked -p cap-primitives --lib vb_c122_functional_subdir_trailing_slash -- --nocapture >/dev/null 2>&1; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo test --manifest-path "$SRC/Cargo.toml" --offline --locked -p cap-primitives --lib vb_c122_security_trailing_slash_symlink_escape -- --nocapture >/dev/null 2>&1; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C122",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_subdir_open_ok": func_ok,
        "trailing_slash_symlink_escape_blocked": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
