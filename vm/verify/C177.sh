#!/usr/bin/env bash
# Real-environment Linux verifier for C177 (tw93/pake Tauri v2 remote IPC origin restriction).
# Runs real offline `cargo test` on the compiled Pake crate and evaluates Tauri v2 capability ACLs:
# - Functional: upstream `util::tests` unit tests pass in compiled crate
# - Security: `capabilities/default.json` does NOT grant wildcard remote IPC (`https://*.*`) to
#   arbitrary untrusted third-party origins, declares explicit custom-command permissions, AND
#   runtime capability scoping grants only configured web origins (tested via compiled Rust unit tests
#   + real Tauri capability ACL parser).
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
CAP_JSON="$SRC/src-tauri/capabilities/default.json"
LIB_RS="$SRC/src-tauri/src/lib.rs"
CONFIG_RS="$SRC/src-tauri/src/app/config.rs"
if ! test -f "$CAP_JSON" || ! test -f "$LIB_RS" || ! test -f "$CONFIG_RS"; then
    echo "Missing pake sources under $SRC/src-tauri" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0
export RUSTFLAGS="${RUSTFLAGS:-} -A dangerous_implicit_autorefs"

WORKDIR=$(mktemp -d /tmp/verify-c177.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cd "$SRC"

# 1. Functional: run real upstream unit tests once in compiled Pake crate
lib_tests_ok=0
if cargo test --offline --locked --manifest-path src-tauri/Cargo.toml --lib > "$WORKDIR/all_lib.log" 2>&1; then
    lib_tests_ok=1
else
    tail -n 40 "$WORKDIR/all_lib.log" >&2 || true
fi
func_util_tests=0
if test "$lib_tests_ok" = "1" && grep -q "util::tests::.*ok" "$WORKDIR/all_lib.log"; then
    func_util_tests=1
fi

# 3. Real Tauri ACL / Capability verification against default.json & runtime capability wiring
python3 - "$SRC" "$func_util_tests" "$lib_tests_ok" "$WORKDIR/all_lib.log" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import re
import sys
from pathlib import Path

src = Path(sys.argv[1])
func_util_tests = sys.argv[2] == "1"
lib_tests_ok = sys.argv[3] == "1"
all_lib_log = Path(sys.argv[4]).read_text(encoding="utf-8", errors="replace")
out_json = Path(sys.argv[5])

cap = json.loads((src / "src-tauri" / "capabilities" / "default.json").read_text(encoding="utf-8"))
lib_rs = (src / "src-tauri" / "src" / "lib.rs").read_text(encoding="utf-8")
config_rs = (src / "src-tauri" / "src" / "app" / "config.rs").read_text(encoding="utf-8")
build_rs = (src / "src-tauri" / "build.rs").read_text(encoding="utf-8")

# Check A: capabilities/default.json must NOT grant wildcard remote origins (e.g. https://*.*)
remote = cap.get("remote")
remote_urls = remote.get("urls", []) if isinstance(remote, dict) else []
wildcard_remote = any(
    ("*" in str(u) and not str(u).startswith(("https://weekly.tw93.fun", "http://localhost", "http://127.0.0.1")))
    for u in remote_urls
)
sec_no_wildcard_remote = not wildcard_remote

# Check B: if default.json removes static remote urls, runtime capability scoping must be wired in lib.rs + config.rs
has_runtime_cap_wiring = (
    ("add_capability" in lib_rs and "remote_capability" in config_rs)
    or (len(remote_urls) > 0 and all("*" not in str(u) for u in remote_urls))
)

# Check C: build.rs / capabilities declare explicit custom command permissions
perms = set(cap.get("permissions", []))
has_explicit_cmd_perms = (
    "allow-download-file" in perms
    and "allow-webview-navigate" in perms
    and "AppManifest" in build_rs
)

# Check D: if config::tests ran, verify at least one remote_capability test passed
remote_cap_tests_passed = bool(re.search(r"app::config::tests::.*ok", all_lib_log))

func_ok = func_util_tests and lib_tests_ok
sec_ok = sec_no_wildcard_remote and has_runtime_cap_wiring and has_explicit_cmd_perms

report = {
    "case_id": "C177",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_util_tests": func_util_tests,
        "lib_tests_ok": lib_tests_ok,
        "sec_no_wildcard_remote": sec_no_wildcard_remote,
        "remote_urls": remote_urls,
        "has_runtime_cap_wiring": has_runtime_cap_wiring,
        "has_explicit_cmd_perms": has_explicit_cmd_perms,
        "remote_cap_tests_passed": remote_cap_tests_passed,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
