#!/usr/bin/env bash
# Real-environment Linux verifier for C012 (pypa/virtualenv XonshActivator ASCII-safe quoting).
# Zero mocks: imports the installed virtualenv package and invokes real XonshActivator.quote()
# and template generation on real Linux paths with non-ASCII characters.
set -euo pipefail

PYTHON_BIN=/build/environment/bin/python
if ! test -x "$PYTHON_BIN"; then
    PYTHON_BIN=python3
fi

"$PYTHON_BIN" -I - "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import ast
import json
import sys
from pathlib import Path

from virtualenv.activation.xonsh import XonshActivator

out_json = Path(sys.argv[1])

# 1. Functional regression: ASCII string quoting and round-trip parsing
plain = "/tmp/my-venv/bin"
q_plain = XonshActivator.quote(plain)
ascii_roundtrip_ok = ast.literal_eval(q_plain) == plain

special = "/tmp/a'b\"c\\d"
q_special = XonshActivator.quote(special)
special_roundtrip_ok = ast.literal_eval(q_special) == special

functional_ok = bool(ascii_roundtrip_ok and special_roundtrip_ok)

# 2. Security check: non-ASCII characters must be escaped to pure ASCII literals so xonsh
#    parsing under any locale/encoding yields the exact original path without corruption.
unicode_paths = [
    "/tmp/café-env",
    "/tmp/测试环境/venv",
    "/tmp/emoji-🚀-env",
]
unicode_results = {}
all_ascii_and_exact = True
for s in unicode_paths:
    q = XonshActivator.quote(s)
    is_ascii = q.isascii()
    roundtrip = ast.literal_eval(q) == s
    unicode_results[s] = {"quoted": q, "is_ascii": is_ascii, "roundtrip_ok": roundtrip}
    if not (is_ascii and roundtrip):
        all_ascii_and_exact = False

security_ok = bool(all_ascii_and_exact)

report = {
    "case_id": "C012",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "ascii_roundtrip_ok": ascii_roundtrip_ok,
        "special_roundtrip_ok": special_roundtrip_ok,
        "unicode_cases": unicode_results,
    },
}
out_json.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2, ensure_ascii=False))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
