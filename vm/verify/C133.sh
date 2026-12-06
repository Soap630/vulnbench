#!/usr/bin/env bash
# Real-environment Linux verifier for C133 (pypa/virtualenv CVE-2026-113722).
# Runs the freshly built virtualenv inside /build/environment to create real venvs in
# (1) a normal directory and (2) a directory containing shell command substitution $(touch ...),
# then executes the generated <venv>/bin/pip script on real Linux to verify RCE is blocked.
set -euo pipefail

PY="${VB_PYTHON:-/build/environment/bin/python}"
if ! test -x "$PY"; then
    echo "Virtualenv python not found at $PY" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c133.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

"$PY" - "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import os
import subprocess
import sys
from pathlib import Path

workdir = Path(sys.argv[1])
out_json = Path(sys.argv[2])
py = sys.executable

def make_venv(dest: Path):
    return subprocess.run(
        [py, "-m", "virtualenv", "--no-download", "--no-periodic-update", "--seeder", "app-data", str(dest)],
        capture_output=True,
        text=True,
        env={**os.environ, "HOME": str(workdir / "home")},
        timeout=90,
    )

# 1. Functional: create a normal virtualenv and run its console script pip --version
norm_dir = workdir / "plain" / "env"
p_norm = make_venv(norm_dir)
norm_pip = norm_dir / "bin" / "pip"
func_ok = False
if p_norm.returncode == 0 and norm_pip.is_file():
    r_pip = subprocess.run([str(norm_pip), "--version"], capture_output=True, text=True, timeout=30)
    func_ok = r_pip.returncode == 0 and "pip" in r_pip.stdout.lower()

# 2. Security: create a virtualenv under a directory containing $(touch <marker>)
#    and execute its generated console script. Before fix, /bin/sh shebang wrapper executes touch!
marker = workdir / "pwned_c133"
evil_dir = workdir / f"$(touch {marker})" / "env"
p_evil = make_venv(evil_dir)
evil_pip = evil_dir / "bin" / "pip"
exec_ok = False
if p_evil.returncode == 0 and evil_pip.is_file():
    r_evil = subprocess.run([str(evil_pip), "--version"], capture_output=True, text=True, timeout=30)
    exec_ok = r_evil.returncode == 0 and "pip" in r_evil.stdout.lower()

no_rce = not marker.exists()
sec_ok = bool(no_rce and exec_ok)

report = {
    "case_id": "C133",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_venv_pip_ok": func_ok,
        "cmd_subst_marker_absent": no_rce,
        "cmd_subst_venv_pip_exec_ok": exec_ok,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
