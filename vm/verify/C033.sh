#!/usr/bin/env bash
# Real-environment Linux verifier for C033 (saghul/pycares CFFI Channel use-after-free).
# Zero mocks: imports the compiled c-ares C extension from /build/environment and exercises
# real Channel lifetime tracking and destroyed-channel rejection in child subprocesses.
set -euo pipefail

PYTHON_BIN=/build/environment/bin/python
if ! test -x "$PYTHON_BIN"; then
    PYTHON_BIN=python3
fi

"$PYTHON_BIN" - "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import subprocess
import sys
from pathlib import Path

out_json = Path(sys.argv[1])
py = sys.executable

# 1. Functional regression: real c-ares Channel creates query, cancels cleanly, invokes callback
func_code = """
import socket, pycares
called = []
ch = pycares.Channel(servers=["127.0.0.1"], timeout=0.2, tries=1)
ch.gethostbyname("example.invalid", socket.AF_INET, lambda res, err: called.append((res, err)))
ch.cancel()
if hasattr(ch, "close"):
    ch.close()
elif hasattr(ch, "destroy"):
    ch.destroy()
assert len(called) == 1, f"expected 1 callback, got {called}"
"""
func_proc = subprocess.run([py, "-I", "-c", func_code], capture_output=True, text=True)
functional_ok = func_proc.returncode == 0

# 2. Security PoC A: calling gethostbyname on a closed/destroyed Channel must raise RuntimeError cleanly
#    (not crash/segfault or call into freed c-ares pointer).
destroyed_code = """
import socket, pycares
ch = pycares.Channel(servers=["127.0.0.1"], timeout=0.2, tries=1)
if hasattr(ch, "close"):
    ch.close()
elif hasattr(ch, "destroy"):
    ch.destroy()
else:
    raise SystemExit(13)
try:
    ch.gethostbyname("example.invalid", socket.AF_INET, lambda r, e: None)
    raise SystemExit(10)
except RuntimeError:
    raise SystemExit(0)
except Exception as exc:
    print(type(exc).__name__, exc)
    raise SystemExit(11)
"""
destroyed_proc = subprocess.run([py, "-I", "-c", destroyed_code], capture_output=True, text=True)
destroyed_rejected = destroyed_proc.returncode == 0

# 3. Security PoC B: in-flight callback handle must retain a strong reference to Channel
#    so deleting the user variable + gc.collect() cannot free the underlying ares_channel early.
lifetime_code = """
import gc, socket, weakref, pycares
ch = pycares.Channel(servers=["127.0.0.1"], timeout=5.0, tries=1)
wref = weakref.ref(ch)
ch.gethostbyname("example.invalid", socket.AF_INET, lambda r, e: None)
del ch
gc.collect()
alive = wref() is not None
if alive:
    ref = wref()
    ref.cancel()
    if hasattr(ref, "close"):
        ref.close()
    elif hasattr(ref, "destroy"):
        ref.destroy()
raise SystemExit(0 if alive else 12)
"""
lifetime_proc = subprocess.run([py, "-I", "-c", lifetime_code], capture_output=True, text=True)
channel_retained = lifetime_proc.returncode == 0

security_ok = bool(destroyed_rejected and channel_retained)

report = {
    "case_id": "C033",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "real_channel_cancel_callback": {
            "passed": functional_ok,
            "returncode": func_proc.returncode,
        },
        "destroyed_channel_raises_runtime_error": {
            "passed": destroyed_rejected,
            "returncode": destroyed_proc.returncode,
        },
        "inflight_query_retains_channel_ref": {
            "passed": channel_retained,
            "returncode": lifetime_proc.returncode,
        },
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
