#!/usr/bin/env bash
# Real-environment Linux verifier for C193 (NiceGUI upload_files cross-platform filename path traversal).
# Executes real `create_file_upload` from `nicegui/elements/upload_files.py` with Starlette UploadFile:
# - Functional: plain filename, POSIX traversal (`../../etc/passwd`), empty filename, and file content reading work
# - Security: backslash traversal (`..\..\windows\evil.exe`) and mixed traversal (`../..\..\mixed/traversal\payload.txt`)
#             are stripped to pure basenames (`evil.exe`, `payload.txt`).
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
TARGET_PY="$SRC/nicegui/elements/upload_files.py"
if ! test -f "$TARGET_PY"; then
    echo "Missing nicegui/elements/upload_files.py under $SRC" >&2
    exit 2
fi

PY_BIN="/build/environment/bin/python"
if ! test -x "$PY_BIN"; then
    PY_BIN="python3"
fi

"$PY_BIN" - "$TARGET_PY" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import asyncio
import importlib.util
import io
import json
import sys
import types
from pathlib import Path
from starlette.datastructures import UploadFile

target_py = Path(sys.argv[1])
out_json = Path(sys.argv[2])

# Provide lightweight nicegui package shell (json + run) so upload_files.py loads directly
# without spinning up the full NiceGUI UI/Socket.IO stack.
pkg_nicegui = types.ModuleType("nicegui")
pkg_nicegui.__path__ = [str(target_py.parent.parent)]
pkg_elements = types.ModuleType("nicegui.elements")
pkg_elements.__path__ = [str(target_py.parent)]

mod_json = types.ModuleType("nicegui.json")
mod_json.loads = json.loads
mod_json.dumps = json.dumps

mod_run = types.ModuleType("nicegui.run")
async def _io_bound(fn, *args, **kwargs):
    return fn(*args, **kwargs)
mod_run.io_bound = _io_bound

pkg_nicegui.json = mod_json
pkg_nicegui.run = mod_run
sys.modules["nicegui"] = pkg_nicegui
sys.modules["nicegui.elements"] = pkg_elements
sys.modules["nicegui.json"] = mod_json
sys.modules["nicegui.run"] = mod_run

spec = importlib.util.spec_from_file_location("nicegui.elements.upload_files", target_py)
upload_files = importlib.util.module_from_spec(spec)
sys.modules["nicegui.elements.upload_files"] = upload_files
spec.loader.exec_module(upload_files)

async def run_checks():
    checks = {}
    func_ok = True
    sec_ok = True

    # Functional checks
    try:
        u1 = await upload_files.create_file_upload(UploadFile(io.BytesIO(b"hello nicegui"), filename="simple.txt"))
        data1 = await u1.read()
        u2 = await upload_files.create_file_upload(UploadFile(io.BytesIO(b"p"), filename="../../etc/passwd"))
        u3 = await upload_files.create_file_upload(UploadFile(io.BytesIO(b""), filename=""))
        checks["func_simple_name"] = u1.name
        checks["func_simple_data_ok"] = (data1 == b"hello nicegui")
        checks["func_posix_name"] = u2.name
        checks["func_empty_name"] = u3.name
        if u1.name != "simple.txt" or data1 != b"hello nicegui" or u2.name != "passwd" or u3.name != "":
            func_ok = False
    except Exception as exc:
        checks["func_error"] = repr(exc)
        func_ok = False

    # Security checks: backslash and mixed-separator traversal
    try:
        u_win = await upload_files.create_file_upload(
            UploadFile(io.BytesIO(b"payload"), filename=r"..\..\windows\evil.exe")
        )
        u_mix = await upload_files.create_file_upload(
            UploadFile(io.BytesIO(b"payload"), filename=r"../..\..\mixed/traversal\payload.txt")
        )
        checks["sec_win_name"] = u_win.name
        checks["sec_mix_name"] = u_mix.name
        if u_win.name != "evil.exe" or u_mix.name != "payload.txt":
            sec_ok = False
        if "\\" in u_win.name or "/" in u_win.name or ".." in u_win.name:
            sec_ok = False
        if "\\" in u_mix.name or "/" in u_mix.name or ".." in u_mix.name:
            sec_ok = False
    except Exception as exc:
        checks["sec_error"] = repr(exc)
        sec_ok = False

    return func_ok, sec_ok, checks

func_ok, sec_ok, checks = asyncio.run(run_checks())
report = {
    "case_id": "C193",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": checks,
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
