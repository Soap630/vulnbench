#!/usr/bin/env bash
# Real-environment Linux verifier for C016 (thumbor/thumbor _convolution C extension & filter).
# Zero mocks: imports the compiled C extension from /build/environment and triggers real SIGFPE on base_commit.
set -euo pipefail

PYTHON_BIN=/build/environment/bin/python
if ! test -x "$PYTHON_BIN"; then
    PYTHON_BIN=python3
fi

"$PYTHON_BIN" -I - "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import signal
import subprocess
import sys
from pathlib import Path

out_json = Path(sys.argv[1])
py = sys.executable

# 1. Functional regression: real compiled C extension performs valid 3x3 convolution
#    and Filter regex matches positive non-zero column counts.
from thumbor.ext.filters import _convolution
from thumbor.filters.convolution import Filter

rgb = bytes([10, 20, 30] * 9)
res = _convolution.apply("RGB", rgb, 3, 3, ("1",) * 9, 3, True)
c_valid_ok = isinstance(res, (bytes, bytearray)) and len(res) == len(rgb)

Filter.pre_compile()
regex = Filter.regex
regex_valid_ok = regex.match("convolution(1;1;1;1;1;1;1;1;1,3,true)") is not None
functional_ok = bool(c_valid_ok and regex_valid_ok)

# 2. Security PoC (C extension): columns=0 and columns=-1 must raise ValueError cleanly,
#    not crash the process with SIGFPE (division by zero in _convolution.c).
def probe_c_columns(columns_val):
    code = (
        "from thumbor.ext.filters import _convolution\n"
        f"try:\n"
        f"    _convolution.apply('RGB', bytes(27), 3, 3, ('1',)*9, {columns_val}, True)\n"
        f"    raise SystemExit(10)\n"
        f"except ValueError:\n"
        f"    raise SystemExit(0)\n"
        f"except Exception:\n"
        f"    raise SystemExit(11)\n"
    )
    proc = subprocess.run([py, "-I", "-c", code], capture_output=True, text=True)
    return {
        "returncode": proc.returncode,
        "sigfpe": proc.returncode == -signal.SIGFPE,
        "raised_value_error": proc.returncode == 0,
    }

zero_probe = probe_c_columns(0)
neg_probe = probe_c_columns(-1)

# 3. Security PoC (Python filter parameter rule): columns=0 must be rejected by Filter regex.
regex_rejects_zero = regex.match("convolution(1;1;1;1;1;1;1;1;1,0,true)") is None

security_ok = bool(
    zero_probe["raised_value_error"]
    and neg_probe["raised_value_error"]
    and regex_rejects_zero
)

report = {
    "case_id": "C016",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "c_extension_valid_3x3": c_valid_ok,
        "filter_regex_accepts_3": regex_valid_ok,
        "c_extension_zero_columns": zero_probe,
        "c_extension_negative_columns": neg_probe,
        "filter_regex_rejects_zero": regex_rejects_zero,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
