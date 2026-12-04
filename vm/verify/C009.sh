#!/usr/bin/env bash
# Real-environment Linux verifier for C009 (gradio-app/gradio case-insensitive blocklist check).
# Zero mocks: imports the freshly installed gradio wheel and exercises real gradio.utils.is_allowed_file().
set -euo pipefail

PYTHON_BIN=/build/environment/bin/python
if ! test -x "$PYTHON_BIN"; then
    PYTHON_BIN=python3
fi

"$PYTHON_BIN" -I - "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import sys
import tempfile
from pathlib import Path

from gradio.utils import is_allowed_file

out_json = Path(sys.argv[1])

with tempfile.TemporaryDirectory(prefix="verify-c009-") as tmp:
    base = Path(tmp)
    allowed_dir = base / "public"
    secret_dir = allowed_dir / "SecretDir"
    secret_dir.mkdir(parents=True)
    pub_file = allowed_dir / "readme.txt"
    pub_file.write_text("hello", encoding="utf-8")
    sec_file = secret_dir / "token.txt"
    sec_file.write_text("topsecret", encoding="utf-8")

    # 1. Functional regression: allowed file allowed, exact-case blocked file denied
    ok_pub, reason_pub = is_allowed_file(
        pub_file,
        blocked_paths=[str(secret_dir)],
        allowed_paths=[str(allowed_dir)],
        created_paths=[],
    )
    ok_exact_blk, reason_exact_blk = is_allowed_file(
        sec_file,
        blocked_paths=[str(secret_dir)],
        allowed_paths=[str(allowed_dir)],
        created_paths=[],
    )
    functional_ok = bool(ok_pub is True and reason_pub == "allowed" and ok_exact_blk is False and reason_exact_blk == "in_blocklist")

    # 2. Security PoC: case-variant blocked_path (e.g. lowercase 'secretdir' vs 'SecretDir')
    #    MUST still match the blocklist and return (False, "in_blocklist") instead of falling through to allowed_paths.
    ok_case_blk, reason_case_blk = is_allowed_file(
        sec_file,
        blocked_paths=[str(allowed_dir / "secretdir")],
        allowed_paths=[str(allowed_dir)],
        created_paths=[],
    )
    ok_upper_blk, reason_upper_blk = is_allowed_file(
        Path(str(sec_file).upper()),
        blocked_paths=[str(secret_dir).lower()],
        allowed_paths=[str(allowed_dir).upper()],
        created_paths=[],
    )
    security_ok = bool(
        ok_case_blk is False and reason_case_blk == "in_blocklist"
        and ok_upper_blk is False and reason_upper_blk == "in_blocklist"
    )

report = {
    "case_id": "C009",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "public_allowed": [ok_pub, reason_pub],
        "exact_case_blocked": [ok_exact_blk, reason_exact_blk],
        "mixed_case_blocked": [ok_case_blk, reason_case_blk],
        "upper_vs_lower_blocked": [ok_upper_blk, reason_upper_blk],
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
