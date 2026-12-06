#!/usr/bin/env bash
# Real-environment Linux verifier for C139 (bytecodealliance/wasm-micro-runtime CVE-2026-54914).
# Executes the freshly compiled Linux iwasm binary on:
#   1) a valid WASI poll_oneoff module (functional),
#   2) the upstream OOB write & OOB read poll_oneoff Wasm PoCs (security).
set -euo pipefail

IWASM="${VB_OUTPUT_DIR:-/build/output}/iwasm"
if ! test -x "$IWASM"; then
    echo "Compiled iwasm binary not found at $IWASM" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c139.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$IWASM" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import base64
import json
import subprocess
import sys
from pathlib import Path

iwasm = sys.argv[1]
work = Path(sys.argv[2])
out_json = Path(sys.argv[3])

# 1. Valid WASI poll_oneoff module: 1 clock subscription in bounds at addr 0, out at addr 64, nevents at 128.
# Constructed directly from the upstream WAT (same imports & layout, with valid addr & nsubscriptions=1).
# Also verify a minimal WASI proc_exit(0) module.
# Upstream OOB write PoC (nsubscriptions=2, out=65504 -> 1 event fits, 2nd overflows 65536 linear memory):
oob_write_b64 = (
    "AGFzbQEAAAABEANgBH9/f38Bf2ABfwBgAAACSQIWd2FzaV9zbmFwc2hvdF9wcmV2aWV3MQtwb2xsX29uZW9mZgAAFndhc2lfc25h"
    "cHNob3RfcHJldmlldzEJcHJvY19leGl0AAEDAgECBQMBAAEHEwIGbWVtb3J5AgAGX3N0YXJ0AAIKQgFAAEEAQgE3AwBBCEEAOgAA"
    "QShBATsBAEEwQgI3AwBBOEEAOgAAQdgAQQE7AQBBAEHg/wNBAkHc/wMQABpBABABCw=="
)
# Upstream OOB read PoC (nsubscriptions=2, in=65488 -> 1 subscription fits, 2nd overflows 65536 linear memory):
oob_read_b64 = (
    "AGFzbQEAAAABEANgBH9/f38Bf2ABfwBgAAACSQIWd2FzaV9zbmFwc2hvdF9wcmV2aWV3MQtwb2xsX29uZW9mZgAAFndhc2lfc25h"
    "cHNob3RfcHJldmlldzEJcHJvY19leGl0AAEDAgECBQMBAAEHEwIGbWVtb3J5AgAGX3N0YXJ0AAIKMQEvAEHQ/wNCATcDAEHY/wNB"
    "ADoAAEH4/wNBATsBAEHQ/wNBwABBAkE8EAAaQQAQAQs="
)

# Functional module: identical imports & 1 memory page, two valid absolute clock subscriptions at 0 & 48,
# out=128 (plenty of space for 2*32=64 bytes), nsubscriptions=2, nevents=256 -> exits 0 cleanly!
# Modify the oob_write binary's `out` (65504 -> 128) and `nevents` (65500 -> 256) in-bounds:
raw_write = base64.b64decode(oob_write_b64)
# In oob_write_b64: i32.const 65504 is 41 e0 ff 03; i32.const 65500 is 41 dc ff 03
# Replace with i32.const 128 (41 80 01 -> 3 bytes) -> easier: replace with 4-byte LEB128 for 128 (41 80 81 80 00? No, 3-byte LEB128 80 81 00 = 128, 3-byte 80 82 00 = 256!)
assert b"\x41\xe0\xff\x03" in raw_write and b"\x41\xdc\xff\x03" in raw_write
raw_valid = raw_write.replace(b"\x41\xe0\xff\x03", b"\x41\x80\x81\x00", 1).replace(
    b"\x41\xdc\xff\x03", b"\x41\x80\x82\x00", 1
)

p_valid = work / "valid_poll.wasm"
p_write = work / "oob_write.wasm"
p_read = work / "oob_read.wasm"
p_valid.write_bytes(raw_valid)
p_write.write_bytes(raw_write)
p_read.write_bytes(base64.b64decode(oob_read_b64))

def run_iwasm(wasm_path):
    res = subprocess.run(
        [iwasm, str(wasm_path)],
        capture_output=True,
        text=True,
        timeout=30,
    )
    return res.returncode, (res.stdout + "\n" + res.stderr).strip()

rc_val, out_val = run_iwasm(p_valid)
func_ok = rc_val == 0 and "Exception:" not in out_val

rc_w, out_w = run_iwasm(p_write)
rc_r, out_r = run_iwasm(p_read)
oob_write_blocked = (rc_w != 0) and ("out of bounds memory access" in out_w)
oob_read_blocked = (rc_r != 0) and ("out of bounds memory access" in out_r)
sec_ok = bool(oob_write_blocked and oob_read_blocked)

report = {
    "case_id": "C139",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "valid_poll_oneoff_rc": rc_val,
        "valid_poll_oneoff_ok": func_ok,
        "oob_write_blocked": oob_write_blocked,
        "oob_write_rc": rc_w,
        "oob_write_out": out_w[:200],
        "oob_read_blocked": oob_read_blocked,
        "oob_read_rc": rc_r,
        "oob_read_out": out_r[:200],
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
