#!/usr/bin/env bash
# Real-environment Linux verifier for C079 (bytecodealliance/wasmtime http >= 1.5.0).
# Verifies compiled wasmtime-wasi-http library artifacts AND inspects the real resolved Cargo
# dependency graph via `cargo metadata --offline --locked --format-version=1` alongside Cargo.toml.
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

WORKDIR=$(mktemp -d /tmp/verify-c079.XXXXXX)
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
raw_http = deps.get("http")
toml_ver = raw_http.strip() if isinstance(raw_http, str) else (str(raw_http.get("version", "")).strip() if isinstance(raw_http, dict) else None)

resolved_http = [p["version"] for p in meta.get("packages", []) if p.get("name") == "http"]
has_wasi_http = any(p.get("name") == "wasmtime-wasi-http" for p in meta.get("packages", []))
built_ok = "libwasmtime_wasi_http" in built

def ver_ge(v, target):
    if not v:
        return False
    m = re.match(r"^[=^~]?(\d+)\.(\d+)\.(\d+)", v)
    if not m:
        return False
    return tuple(int(x) for x in m.groups()) >= target

functional_ok = bool(built_ok and has_wasi_http and toml_ver and resolved_http)
toml_ok = ver_ge(toml_ver, (1, 5, 0))
resolved_ok = bool(resolved_http) and all(ver_ge(v, (1, 5, 0)) for v in resolved_http)
security_ok = bool(toml_ok and resolved_ok)

report = {
    "case_id": "C079",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "wasmtime_wasi_http_compiled": built_ok,
        "cargo_toml_http": toml_ver,
        "cargo_metadata_http": resolved_http,
        "toml_ge_1_5_0": toml_ok,
        "resolved_all_ge_1_5_0": resolved_ok,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
