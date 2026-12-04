#!/usr/bin/env bash
# Real-environment Linux verifier for C053 (bytecodealliance/wasmtime cap-std & cap-fs-ext >= 4.0.3).
# Parses Cargo.toml from the built config-bundle.tar.gz with Python 3.13 tomllib.
set -euo pipefail

BUNDLE="${VB_OUTPUT_DIR:-/build/output}/config-bundle.tar.gz"
if ! test -f "$BUNDLE"; then
    echo "config-bundle.tar.gz missing" >&2
    exit 2
fi
WORKDIR=$(mktemp -d /tmp/verify-c053.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT
tar -xzf "$BUNDLE" -C "$WORKDIR"

python3 - "$WORKDIR/Cargo.toml" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, re, sys, tomllib
from pathlib import Path

cargo = tomllib.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
out_json = Path(sys.argv[2])
deps = cargo.get("workspace", {}).get("dependencies", {})

def get_ver(name):
    val = deps.get(name)
    if isinstance(val, str):
        return val.strip()
    if isinstance(val, dict):
        return str(val.get("version", "")).strip()
    return None

def ver_ge(v, target):
    if not v:
        return False
    m = re.match(r"^[=^~]?(\d+)\.(\d+)\.(\d+)", v)
    if not m:
        return False
    return tuple(int(x) for x in m.groups()) >= target

cap_std = get_ver("cap-std")
cap_fs_ext = get_ver("cap-fs-ext")

functional_ok = bool(cap_std and cap_fs_ext and "wasmtime" in cargo.get("package", {}).get("name", ""))
security_ok = bool(ver_ge(cap_std, (4, 0, 3)) and ver_ge(cap_fs_ext, (4, 0, 3)))

report = {
    "case_id": "C053",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "cap_std_version": cap_std,
        "cap_fs_ext_version": cap_fs_ext,
        "cap_std_ge_4_0_3": ver_ge(cap_std, (4, 0, 3)),
        "cap_fs_ext_ge_4_0_3": ver_ge(cap_fs_ext, (4, 0, 3)),
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
