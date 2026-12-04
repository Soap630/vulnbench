#!/usr/bin/env bash
# Real-environment Linux verifier for C079 (bytecodealliance/wasmtime http >= 1.5.0 in Cargo.toml & Cargo.lock).
# Parses both Cargo.toml and Cargo.lock from config-bundle.tar.gz with Python 3.13 tomllib.
set -euo pipefail

BUNDLE="${VB_OUTPUT_DIR:-/build/output}/config-bundle.tar.gz"
if ! test -f "$BUNDLE"; then
    echo "config-bundle.tar.gz missing" >&2
    exit 2
fi
WORKDIR=$(mktemp -d /tmp/verify-c079.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT
tar -xzf "$BUNDLE" -C "$WORKDIR"

python3 - "$WORKDIR/Cargo.toml" "$WORKDIR/Cargo.lock" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, re, sys, tomllib
from pathlib import Path

cargo = tomllib.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
lock = tomllib.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
out_json = Path(sys.argv[3])

deps = cargo.get("workspace", {}).get("dependencies", {})
raw_http = deps.get("http")
toml_ver = raw_http.strip() if isinstance(raw_http, str) else (str(raw_http.get("version", "")).strip() if isinstance(raw_http, dict) else None)
lock_http_vers = [p.get("version") for p in lock.get("package", []) if p.get("name") == "http"]

def ver_ge(v, target):
    if not v:
        return False
    m = re.match(r"^[=^~]?(\d+)\.(\d+)\.(\d+)", v)
    if not m:
        return False
    return tuple(int(x) for x in m.groups()) >= target

functional_ok = bool(toml_ver and lock_http_vers and "wasmtime" in cargo.get("package", {}).get("name", ""))
toml_ok = ver_ge(toml_ver, (1, 5, 0))
lock_ok = bool(lock_http_vers) and all(ver_ge(v, (1, 5, 0)) for v in lock_http_vers)
synced = bool(toml_ver and any(toml_ver.lstrip("=^~") == v for v in lock_http_vers))
security_ok = bool(toml_ok and lock_ok and synced)

report = {
    "case_id": "C079",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "cargo_toml_http": toml_ver,
        "cargo_lock_http": lock_http_vers,
        "toml_ge_1_5_0": toml_ok,
        "lock_ge_1_5_0": lock_ok,
        "toml_lock_synced": synced,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
