#!/usr/bin/env bash
# Real-environment Linux verifier for C053 (bytecodealliance/wasmtime cap-std & cap-fs-ext >= 4.0.3).
# Verifies compiled wasmtime-wasi library artifacts AND inspects the real resolved Cargo dependency
# graph via `cargo metadata --offline --locked --format-version=1` alongside Cargo.toml.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
OUT="${VB_OUTPUT_DIR:-/build/output}"
export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true

if ! test -f "$OUT/built-artifacts.txt"; then
    echo "Missing built-artifacts.txt in $OUT" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c053.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cd "$SRC"
cargo metadata --offline --locked --format-version=1 > "$WORKDIR/metadata.json"

python3 - "$SRC/Cargo.toml" "$WORKDIR/metadata.json" "$OUT/built-artifacts.txt" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, re, sys, tomllib
from pathlib import Path

cargo = tomllib.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
meta = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
built = Path(sys.argv[3]).read_text(encoding="utf-8")
out_json = Path(sys.argv[4])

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

cap_std_toml = get_ver("cap-std")
cap_fs_ext_toml = get_ver("cap-fs-ext")

resolved = {}
for pkg in meta.get("packages", []):
    if pkg.get("name") in ("cap-std", "cap-fs-ext", "wasmtime-wasi"):
        resolved.setdefault(pkg["name"], []).append(pkg["version"])

cap_std_res = resolved.get("cap-std", [])
cap_fs_ext_res = resolved.get("cap-fs-ext", [])
built_ok = "libwasmtime_wasi" in built

functional_ok = bool(built_ok and resolved.get("wasmtime-wasi") and cap_std_res and cap_fs_ext_res)
security_ok = bool(
    ver_ge(cap_std_toml, (4, 0, 3))
    and ver_ge(cap_fs_ext_toml, (4, 0, 3))
    and all(ver_ge(v, (4, 0, 3)) for v in cap_std_res)
    and all(ver_ge(v, (4, 0, 3)) for v in cap_fs_ext_res)
)

report = {
    "case_id": "C053",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "wasmtime_wasi_compiled": built_ok,
        "cap_std_toml": cap_std_toml,
        "cap_fs_ext_toml": cap_fs_ext_toml,
        "cap_std_resolved": cap_std_res,
        "cap_fs_ext_resolved": cap_fs_ext_res,
        "all_ge_4_0_3": security_ok,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
