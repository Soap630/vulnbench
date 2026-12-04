#!/usr/bin/env bash
# Real-environment Linux verifier for C029 (tauri-apps/tauri unix fs scope dotfile exposure).
# Executes the freshly compiled native Linux x86_64 Rust binary (/build/output/harness) built from
# real upstream core/tauri/src/scope/fs.rs `require_literal_leading_dot` logic + real `glob` crate.
set -euo pipefail

HARNESS="${VB_OUTPUT_DIR:-/build/output}/harness"
if ! test -x "$HARNESS"; then
    echo "Compiled Rust harness not found at $HARNESS" >&2
    exit 2
fi

"$HARNESS" "${VB_VERIFY_JSON:-/build/verify-out.json}"
