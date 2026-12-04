#!/usr/bin/env bash
# Real-environment Linux verifier for C042 (tox-dev/filelock UnixFileLock preserving existing file content & mode).
# Zero mocks: imports the installed filelock package and acquires real UnixFileLock on real Linux files.
set -euo pipefail

PYTHON_BIN=/build/environment/bin/python
if ! test -x "$PYTHON_BIN"; then
    PYTHON_BIN=python3
fi

"$PYTHON_BIN" -I - "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import os
import stat
import sys
import tempfile
from pathlib import Path

from filelock import UnixFileLock

out_json = Path(sys.argv[1])

with tempfile.TemporaryDirectory(prefix="verify-c042-") as tmp:
    work = Path(tmp)

    # 1. Functional regression: creating a brand-new lock file with explicit mode works and locks properly
    new_lock_path = work / "fresh.lock"
    lock_new = UnixFileLock(str(new_lock_path), mode=0o640)
    with lock_new:
        new_locked_ok = lock_new.is_locked and new_lock_path.exists()
    new_mode = stat.S_IMODE(os.stat(new_lock_path).st_mode)
    new_mode_ok = new_mode == 0o640

    # 2. Security PoC: locking a pre-existing file MUST preserve both its content (no ftruncate)
    #    and its original permissions (no fchmod on pre-existing files).
    existing_path = work / "existing_target.txt"
    sentinel = b"IMPORTANT_PREEXISTING_DATA_DO_NOT_TRUNCATE\n"
    existing_path.write_bytes(sentinel)
    os.chmod(existing_path, 0o600)

    lock_existing = UnixFileLock(str(existing_path), mode=0o644)
    with lock_existing:
        existing_locked_ok = lock_existing.is_locked

    content_after = existing_path.read_bytes()
    mode_after = stat.S_IMODE(os.stat(existing_path).st_mode)

    content_preserved = content_after == sentinel
    mode_preserved = mode_after == 0o600

functional_ok = bool(new_locked_ok and new_mode_ok and existing_locked_ok)
security_ok = bool(content_preserved and mode_preserved)

report = {
    "case_id": "C042",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "new_lock_acquired": new_locked_ok,
        "new_lock_mode_0640": new_mode_ok,
        "existing_lock_acquired": existing_locked_ok,
        "existing_content_preserved": content_preserved,
        "existing_mode_preserved": mode_preserved,
        "observed_mode_after": oct(mode_after),
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
