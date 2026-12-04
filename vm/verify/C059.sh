#!/usr/bin/env bash
# Real-environment Linux verifier for C059 (tauri-apps/plugins-workspace shell default open allowlist).
# Zero mocks: compiles real plugins/shell/src/config.rs + real open_scope() from plugins/shell/src/lib.rs
# with real rustc + vendored serde/regex crates into a native Linux amd64 ELF binary and executes it.
set -euo pipefail

HARNESS="${VB_OUTPUT_DIR:-/build/output}/harness"
if ! test -x "$HARNESS"; then
    echo "Compiled Rust harness binary missing at $HARNESS" >&2
    exit 2
fi

"$HARNESS" "${VB_VERIFY_JSON:-/build/verify-out.json}"
