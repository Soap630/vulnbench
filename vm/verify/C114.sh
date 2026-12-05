#!/usr/bin/env bash
# Real-environment Linux verifier for C114 (tw93/pake download filename traversal sanitization).
# Runs real offline `cargo test --offline --locked --manifest-path src-tauri/Cargo.toml` against the
# compiled Pake Tauri crate in /build/cargo-target, testing real `check_file_or_append`,
# `sanitize_download_filename`, and verifying invoke.rs & window.rs call it on download filenames.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
UTIL_RS="$SRC/src-tauri/src/util.rs"
INVOKE_RS="$SRC/src-tauri/src/app/invoke.rs"
WINDOW_RS="$SRC/src-tauri/src/app/window.rs"
if ! test -f "$UTIL_RS" || ! test -f "$INVOKE_RS" || ! test -f "$WINDOW_RS"; then
    echo "Missing pake Rust sources under $SRC/src-tauri/src" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c114.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cd "$SRC"

# 1. Functional regression: run real upstream `util::tests::check_file_or_append` tests in the compiled crate
func_ok=0
if cargo test --offline --locked --manifest-path src-tauri/Cargo.toml --lib check_file_or_append -- --nocapture > "$WORKDIR/func.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/func.log"; then
    func_ok=1
fi
cat "$WORKDIR/func.log"

# 2. Security test: append real unit test invoking `sanitize_download_filename` inside compiled `util.rs`
#    and verify both invoke.rs and window.rs pass download filenames through it.
cp "$UTIL_RS" "$WORKDIR/util.rs.orig"
cat >> "$UTIL_RS" <<'RS'

#[cfg(test)]
mod vb_c114_verify {
    use super::*;
    use std::path::PathBuf;

    #[test]
    fn vb_c114_security_sanitize_download_filename_traversal() {
        assert_eq!(sanitize_download_filename("report.pdf"), "report.pdf");
        assert_eq!(sanitize_download_filename("../../etc/cron.d/pwn"), "pwn");
        assert_eq!(sanitize_download_filename("..\\..\\evil\\payload.sh"), "payload.sh");
        assert_eq!(sanitize_download_filename(".."), "download");
        assert_eq!(sanitize_download_filename("."), "download");
        assert_eq!(sanitize_download_filename("   "), "download");
        let base = PathBuf::from("/tmp/pake-downloads");
        let joined = base.join(sanitize_download_filename("../../escape.txt"));
        assert_eq!(joined, PathBuf::from("/tmp/pake-downloads/escape.txt"));
    }
}
RS

sec_test_ok=0
if cargo test --offline --locked --manifest-path src-tauri/Cargo.toml --lib vb_c114_security_sanitize_download_filename_traversal -- --nocapture > "$WORKDIR/sec.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec.log"; then
    sec_test_ok=1
fi
cat "$WORKDIR/sec.log"
cp "$WORKDIR/util.rs.orig" "$UTIL_RS"

python3 - "$func_ok" "$sec_test_ok" "$INVOKE_RS" "$WINDOW_RS" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "1"
sec_test_ok = sys.argv[2] == "1"
invoke_txt = Path(sys.argv[3]).read_text(encoding="utf-8")
window_txt = Path(sys.argv[4]).read_text(encoding="utf-8")

invoke_uses = "sanitize_download_filename(" in invoke_txt
window_uses = "sanitize_download_filename(" in window_txt
sec_ok = bool(sec_test_ok and invoke_uses and window_uses)

report = {
    "case_id": "C114",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "cargo_test_check_file_or_append": func_ok,
        "cargo_test_sanitize_download_filename": sec_test_ok,
        "invoke_rs_sanitizes_download": invoke_uses,
        "window_rs_sanitizes_download": window_uses,
    },
}
Path(sys.argv[5]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
