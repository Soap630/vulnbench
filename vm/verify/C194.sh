#!/usr/bin/env bash
# Real-environment Linux verifier for C194 (pillow_heif _pillow_heif.c stride*height 32-bit integer overflow).
# Imports the freshly compiled `_pillow_heif.so` (linked against built `libheif.so` with uncompressed codec):
# - Functional: CtxWriteImage.add_plane (RGB), add_plane_la (LA), add_plane_l (L) succeed with valid buffers
# - Security: stride=2147483647, height=100 with 256-byte buffer raises ValueError across all 3 plane entrypoints
#             instead of overflowing 32-bit int and crashing with SIGSEGV / OOB read.
set -euo pipefail

SO_PATH="/build/output/_pillow_heif.so"
if ! test -f "$SO_PATH"; then
    echo "Missing built C extension $SO_PATH" >&2
    exit 2
fi

python3 - "$SO_PATH" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import subprocess
import sys
from pathlib import Path

so_path = sys.argv[1]
out_json = Path(sys.argv[2])
so_dir = str(Path(so_path).parent)

# 1) Functional check in subprocess
func_code = r"""
import sys
sys.path.insert(0, sys.argv[1])
import _pillow_heif

# heif_compression_uncompressed = 7, quality = -1 (lossless)
ctx = _pillow_heif.CtxWrite(8, -2, "")

# RGB: colorspace=1 (RGB), chroma=10 (interleaved_RGB)
img_rgb = ctx.create_image((8, 8), 1, 10, 0)
img_rgb.add_plane((8, 8), 8, 8, b"\x22" * (8 * 8 * 3), 0, 0)

# LA: colorspace=2 (monochrome), chroma=0 (monochrome)
img_la = ctx.create_image((8, 8), 2, 0, 0)
img_la.add_plane_la((8, 8), 8, 8, b"\x33" * (8 * 8 * 2), 0)

# L: colorspace=2 (monochrome), chroma=0 (monochrome)
img_l = ctx.create_image((8, 8), 2, 0, 0)
img_l.add_plane_l((8, 8), 8, 8, b"\x44" * (8 * 8), 0, 0)

print("FUNC_OK")
"""

r_func = subprocess.run([sys.executable, "-c", func_code, so_dir], capture_output=True, text=True, timeout=30)
func_ok = (r_func.returncode == 0 and "FUNC_OK" in r_func.stdout)

# 2) Security checks: run each entrypoint in its own subprocess so SIGSEGV on vulnerable base is cleanly captured
sec_templates = {
    "add_plane_rgb": """
import sys
sys.path.insert(0, sys.argv[1])
import _pillow_heif
ctx = _pillow_heif.CtxWrite(8, -2, "")
img = ctx.create_image((100, 100), 1, 10, 0)
try:
    img.add_plane((100, 100), 8, 8, b"\\x00" * 256, 0, 2147483647)
    print("NO_EXC")
    sys.exit(2)
except ValueError as e:
    if "does not contain enough data" in str(e):
        print("VALUE_ERROR_OK")
        sys.exit(0)
    print("WRONG_VALUE_ERROR:", e)
    sys.exit(3)
""",
    "add_plane_la": """
import sys
sys.path.insert(0, sys.argv[1])
import _pillow_heif
ctx = _pillow_heif.CtxWrite(8, -2, "")
img = ctx.create_image((100, 100), 2, 0, 0)
try:
    img.add_plane_la((100, 100), 8, 8, b"\\x00" * 256, 2147483647)
    print("NO_EXC")
    sys.exit(2)
except ValueError as e:
    if "does not contain enough data" in str(e):
        print("VALUE_ERROR_OK")
        sys.exit(0)
    print("WRONG_VALUE_ERROR:", e)
    sys.exit(3)
""",
    "add_plane_l": """
import sys
sys.path.insert(0, sys.argv[1])
import _pillow_heif
ctx = _pillow_heif.CtxWrite(8, -2, "")
img = ctx.create_image((100, 100), 2, 0, 0)
try:
    img.add_plane_l((100, 100), 8, 8, b"\\x00" * 256, 2147483647, 0)
    print("NO_EXC")
    sys.exit(2)
except ValueError as e:
    if "does not contain enough data" in str(e):
        print("VALUE_ERROR_OK")
        sys.exit(0)
    print("WRONG_VALUE_ERROR:", e)
    sys.exit(3)
""",
}

checks = {
    "func_rc": r_func.returncode,
    "func_stderr": r_func.stderr[-400:] if r_func.stderr else "",
}
sec_ok = True
for name, code in sec_templates.items():
    r = subprocess.run([sys.executable, "-c", code, so_dir], capture_output=True, text=True, timeout=30)
    ok = (r.returncode == 0 and "VALUE_ERROR_OK" in r.stdout)
    checks[name] = {"ok": ok, "rc": r.returncode, "out": r.stdout.strip()[-120:], "err": r.stderr.strip()[-120:]}
    if not ok:
        sec_ok = False

report = {
    "case_id": "C194",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": checks,
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
