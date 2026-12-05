#!/usr/bin/env bash
# Real-environment Linux verifier for C059 (tauri-apps/plugins-workspace tauri-plugin-shell open scope).
# Runs real offline `cargo test --offline --locked -p tauri-plugin-shell --lib` against the compiled
# crate in /build/cargo-target, exercising real `config::ShellAllowlistOpen`, `open_scope()`, and
# `scope::OpenScope::open()` regex/denial validation.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
LIB_RS="$SRC/plugins/shell/src/lib.rs"
if ! test -f "$LIB_RS"; then
    echo "Missing $LIB_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c059.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cp "$LIB_RS" "$WORKDIR/lib.rs.orig"

cat >> "$LIB_RS" <<'RS'

#[cfg(test)]
mod vb_c059_verify {
    use super::*;

    #[test]
    fn vb_c059_functional_explicit_open_scopes() {
        let enabled = open_scope(&config::ShellAllowlistOpen::Flag(true));
        let re = enabled.open.as_ref().expect("Flag(true) should produce default regex");
        assert!(re.is_match("https://example.com/docs"));
        assert!(re.is_match("mailto:security@example.com"));
        assert!(!re.is_match("file:///etc/passwd"));

        let custom = open_scope(&config::ShellAllowlistOpen::Validate(
            r"https://trusted\.example\.com/.*".to_string(),
        ));
        let cre = custom.open.as_ref().expect("Validate should produce custom regex");
        assert!(cre.is_match("https://trusted.example.com/page"));
        assert!(!cre.is_match("https://evil.example.com/page"));
    }

    #[test]
    fn vb_c059_security_default_and_disabled_scopes_block_arbitrary_paths() {
        // 1. Default config (unset) MUST produce a validation regex that blocks file:/// & arbitrary executables
        let def_scope = open_scope(&config::ShellAllowlistOpen::default());
        let re = def_scope
            .open
            .as_ref()
            .expect("Default ShellAllowlistOpen must enforce default URL validation regex (not None)");
        assert!(re.is_match("https://example.com/ok"));
        assert!(!re.is_match("file:///etc/passwd"));
        assert!(!re.is_match("/bin/sh"));

        // 2. Flag(false) MUST return an OpenScope that rejects open() calls with Err(Validation)
        //    (On vulnerable base commit, open: None bypassed validation and tried to execute the path!)
        let disabled = open_scope(&config::ShellAllowlistOpen::Flag(false));
        assert!(disabled.open.is_none());
        // Pass a nonexistent path so even if buggy it won't launch a real app, and assert Validation error
        let res = disabled.open("/nonexistent-vb-c059-probe-path", None);
        assert!(
            matches!(res, Err(scope::Error::Validation { .. })),
            "Flag(false) OpenScope::open must return Err(scope::Error::Validation), got {res:?}"
        );
    }
}
RS

cd "$SRC"
func_ok=0
sec_ok=0
if cargo test --offline --locked -p tauri-plugin-shell --lib vb_c059_functional_explicit_open_scopes -- --nocapture > "$WORKDIR/func.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/func.log"; then
    func_ok=1
fi
cat "$WORKDIR/func.log"

if cargo test --offline --locked -p tauri-plugin-shell --lib vb_c059_security_default_and_disabled_scopes_block_arbitrary_paths -- --nocapture > "$WORKDIR/sec.log" 2>&1 && grep -qE "test result: ok\. [1-9][0-9]* passed; 0 failed;" "$WORKDIR/sec.log"; then
    sec_ok=1
fi
cat "$WORKDIR/sec.log"

cp "$WORKDIR/lib.rs.orig" "$LIB_RS"

python3 - "$func_ok" "$sec_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path
func_ok = sys.argv[1] == "1"
sec_ok = sys.argv[2] == "1"
report = {
    "case_id": "C059",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "cargo_test_explicit_open_scopes": func_ok,
        "cargo_test_default_and_disabled_scopes_block_arbitrary_paths": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
