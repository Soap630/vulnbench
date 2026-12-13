#!/usr/bin/env bash
# Real-environment Linux verifier for C185 (WAMR libc-uvwasi wasi_path_symlink sandbox escape).
# Runs the freshly compiled Linux `iwasm` binary (with WAMR_BUILD_LIBC_UVWASI=1) against real
# WASI .wasm modules calling `wasi_snapshot_preview1.path_symlink`:
# - Functional: creating a symlink inside --dir=<sandbox> pointing to an existing in-sandbox file succeeds
# - Security: creating symlinks pointing to `/etc/passwd` or `../../outside.txt` is rejected with
#   non-zero WASI errno and no escaping symlink is created inside the sandbox.
set -euo pipefail

IWASM="${VB_OUTPUT_DIR:-/build/output}/iwasm"
if ! test -x "$IWASM"; then
    echo "Compiled iwasm binary not found at $IWASM" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c185.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$IWASM" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import os
import subprocess
import sys
from pathlib import Path

iwasm = sys.argv[1]
work = Path(sys.argv[2])
out_json = Path(sys.argv[3])

def uleb(n: int) -> bytes:
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)

def sleb(n: int) -> bytes:
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if (n == 0 and (b & 0x40) == 0) or (n == -1 and (b & 0x40) != 0):
            out.append(b)
            return bytes(out)
        out.append(b | 0x80)

def sec(sec_id: int, payload: bytes) -> bytes:
    return bytes([sec_id]) + uleb(len(payload)) + payload

def str_b(s: str) -> bytes:
    b = s.encode("utf-8")
    return uleb(len(b)) + b

def build_symlink_wasm(old_path: str, new_path: str) -> bytes:
    old_b = old_path.encode("utf-8")
    new_b = new_path.encode("utf-8")
    old_off = 16
    new_off = 128

    # Types:
    # 0: (i32,i32,i32,i32,i32) -> (i32)  [path_symlink]
    # 1: (i32) -> ()                     [proc_exit]
    # 2: () -> ()                        [_start]
    types = uleb(3) + (
        b"\x60\x05\x7f\x7f\x7f\x7f\x7f\x01\x7f"
        + b"\x60\x01\x7f\x00"
        + b"\x60\x00\x00"
    )
    # Imports:
    imports = uleb(2) + (
        str_b("wasi_snapshot_preview1") + str_b("path_symlink") + b"\x00" + uleb(0)
        + str_b("wasi_snapshot_preview1") + str_b("proc_exit") + b"\x00" + uleb(1)
    )
    # Function section: func 2 has type 2
    funcs = uleb(1) + uleb(2)
    # Memory section: 1 memory, min 1 page
    mems = uleb(1) + b"\x00" + uleb(1)
    # Exports: memory + _start
    exports = uleb(2) + (
        str_b("memory") + b"\x02" + uleb(0)
        + str_b("_start") + b"\x00" + uleb(2)
    )
    # Body of _start: path_symlink(old_off, len(old_b), 3, new_off, len(new_b)) -> proc_exit(errno)
    body = (
        b"\x00"  # 0 locals
        + b"\x41" + sleb(old_off)
        + b"\x41" + sleb(len(old_b))
        + b"\x41" + sleb(3)
        + b"\x41" + sleb(new_off)
        + b"\x41" + sleb(len(new_b))
        + b"\x10" + uleb(0)  # call path_symlink
        + b"\x10" + uleb(1)  # call proc_exit
        + b"\x0b"
    )
    code = uleb(1) + uleb(len(body)) + body
    # Data section: two active segments
    seg1 = b"\x00\x41" + sleb(old_off) + b"\x0b" + uleb(len(old_b)) + old_b
    seg2 = b"\x00\x41" + sleb(new_off) + b"\x0b" + uleb(len(new_b)) + new_b
    data = uleb(2) + seg1 + seg2

    return (
        b"\x00asm\x01\x00\x00\x00"
        + sec(1, types)
        + sec(2, imports)
        + sec(3, funcs)
        + sec(5, mems)
        + sec(7, exports)
        + sec(10, code)
        + sec(11, data)
    )

sandbox = work / "sandbox"
sandbox.mkdir()
(sandbox / "inside.txt").write_text("safe-in-sandbox", encoding="utf-8")
(work / "outside.txt").write_text("secret-outside", encoding="utf-8")

def run_wasm(name: str, old_p: str, new_p: str):
    wpath = work / f"{name}.wasm"
    wpath.write_bytes(build_symlink_wasm(old_p, new_p))
    r = subprocess.run(
        [iwasm, f"--dir={sandbox}", str(wpath)],
        capture_output=True, text=True, timeout=30,
    )
    return r.returncode, (r.stdout + r.stderr).strip()

# 1. Functional: in-sandbox symlink to existing inside.txt succeeds
rc_good, out_good = run_wasm("good", "inside.txt", "good_link")
good_link = sandbox / "good_link"
func_ok = (rc_good == 0) and good_link.is_symlink() and (os.readlink(good_link) == "inside.txt")

# 2. Security A: absolute path /etc/passwd symlink MUST fail
rc_abs, out_abs = run_wasm("evil_abs", "/etc/passwd", "evil_abs_link")
evil_abs = sandbox / "evil_abs_link"
sec_abs_blocked = (rc_abs != 0) and (not evil_abs.is_symlink()) and (not evil_abs.exists())

# 3. Security B: relative traversal ../outside.txt symlink MUST fail
rc_rel, out_rel = run_wasm("evil_rel", "../outside.txt", "evil_rel_link")
evil_rel = sandbox / "evil_rel_link"
sec_rel_blocked = (rc_rel != 0) and (not evil_rel.is_symlink()) and (not evil_rel.exists())

sec_ok = sec_abs_blocked and sec_rel_blocked
report = {
    "case_id": "C185",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_inbounds_symlink_ok": func_ok,
        "good_rc": rc_good,
        "good_out": out_good[:200],
        "sec_abs_blocked": sec_abs_blocked,
        "abs_rc": rc_abs,
        "sec_rel_blocked": sec_rel_blocked,
        "rel_rc": rc_rel,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
