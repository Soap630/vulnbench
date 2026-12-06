#!/usr/bin/env bash
# Real-environment Linux verifier for C129 (comex/rust-shlex CVE-2024-58266).
# Compiles the shlex crate and executes real Linux /bin/bash on shlex::quote outputs,
# verifying brace expansion ({a,b}) and non-ASCII bytes are quoted rather than split by bash.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
TARGET_RS="$SRC/src/lib.rs"
if ! test -f "$TARGET_RS"; then
    echo "Missing $TARGET_RS" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0

WORKDIR=$(mktemp -d /tmp/verify-c129.XXXXXX)
trap 'cp "$WORKDIR/lib.rs.orig" "$TARGET_RS" 2>/dev/null || true; rm -rf "$WORKDIR"' EXIT

cp "$TARGET_RS" "$WORKDIR/lib.rs.orig"
cat >> "$TARGET_RS" <<'RS'

#[cfg(test)]
mod vb_c129_verify {
    use super::*;
    use std::process::Command;

    fn run_bash_args(quoted: &str) -> Vec<String> {
        let script = format!("printf '%s\\n' {}", quoted);
        let out = Command::new("/bin/bash")
            .arg("-c")
            .arg(&script)
            .output()
            .expect("spawn /bin/bash");
        assert!(out.status.success(), "bash failed: {:?}", out);
        String::from_utf8_lossy(&out.stdout)
            .lines()
            .map(|s| s.to_string())
            .collect()
    }

    #[test]
    fn vb_c129_functional_normal_quoting() {
        assert_eq!(quote("hello_world-1.2"), "hello_world-1.2");
        let q = quote("hello world");
        assert_eq!(run_bash_args(&q), vec!["hello world"]);
        assert_eq!(quote(""), "\"\"");
    }

    #[test]
    fn vb_c129_security_brace_expansion_and_non_ascii_quoted() {
        let q_brace = quote("{alpha,beta}");
        let args = run_bash_args(&q_brace);
        assert_eq!(
            args,
            vec!["{alpha,beta}"],
            "VULNERABLE: bash expanded unquoted brace expression {q_brace:?} into {args:?}"
        );
        let q_bytes = crate::bytes::quote(b"\x80foo");
        assert!(
            q_bytes.starts_with(b"\"") || q_bytes.starts_with(b"'"),
            "VULNERABLE: non-ASCII byte sequence was not quoted: {:?}",
            q_bytes
        );
    }
}
RS

FUNC_OK=false
if cargo test --manifest-path "$SRC/Cargo.toml" --offline --locked --lib vb_c129_functional_normal_quoting -- --nocapture >/dev/null 2>&1; then
    FUNC_OK=true
fi

SEC_OK=false
if cargo test --manifest-path "$SRC/Cargo.toml" --offline --locked --lib vb_c129_security_brace_expansion_and_non_ascii_quoted -- --nocapture >/dev/null 2>&1; then
    SEC_OK=true
fi

python3 - "$FUNC_OK" "$SEC_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

func_ok = sys.argv[1] == "true"
sec_ok = sys.argv[2] == "true"
report = {
    "case_id": "C129",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_quoting_ok": func_ok,
        "brace_expansion_and_non_ascii_quoted": sec_ok,
    },
}
Path(sys.argv[3]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
