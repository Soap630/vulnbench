#!/usr/bin/env bash
# Real-environment Linux verifier for C189 (FH6-HorizonTuner Tauri v2 overlay capability & main-window IPC isolation).
# Runs real offline `cargo test --lib` on compiled `frontend/src-tauri` crate and validates:
# - Functional: compiled Tauri crate unit tests pass and main-capability still grants core window perms to "main"
# - Security: `tauri.conf.json` main-capability restricts `windows` strictly to `["main"]` (not "overlay"),
#   removes wildcard loopback `remote.urls`, and `frontend/src-tauri/src/lib.rs` enforces main-window caller
#   label authorization checks on privileged IPC commands.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
CONF_JSON="$SRC/frontend/src-tauri/tauri.conf.json"
LIB_RS="$SRC/frontend/src-tauri/src/lib.rs"
if ! test -f "$CONF_JSON" || ! test -f "$LIB_RS"; then
    echo "Missing FH6-HorizonTuner Tauri sources under $SRC/frontend/src-tauri" >&2
    exit 2
fi

export CARGO_HOME=/build/home/cargo
export CARGO_TARGET_DIR=/build/cargo-target
export CARGO_NET_OFFLINE=true
export CARGO_BUILD_JOBS=2
export CARGO_INCREMENTAL=0
export RUSTFLAGS="${RUSTFLAGS:-} -A dangerous_implicit_autorefs"

WORKDIR=$(mktemp -d /tmp/verify-c189.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cd "$SRC"

lib_tests_ok=0
if cargo test --offline --locked --manifest-path frontend/src-tauri/Cargo.toml --lib > "$WORKDIR/lib_tests.log" 2>&1; then
    lib_tests_ok=1
else
    tail -n 40 "$WORKDIR/lib_tests.log" >&2 || true
fi

python3 - "$CONF_JSON" "$LIB_RS" "$lib_tests_ok" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import sys
from pathlib import Path

conf = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
lib_rs = Path(sys.argv[2]).read_text(encoding="utf-8")
lib_tests_ok = sys.argv[3] == "1"
out_json = Path(sys.argv[4])

caps = (conf.get("app") or {}).get("security", {}).get("capabilities", [])
main_cap = next((c for c in caps if isinstance(c, dict) and c.get("identifier") == "main-capability"), None)

func_main_cap_present = bool(main_cap and "main" in main_cap.get("windows", []) and len(main_cap.get("permissions", [])) > 0)
windows = list(main_cap.get("windows", [])) if main_cap else []
remote = main_cap.get("remote") if main_cap else None
remote_urls = remote.get("urls", []) if isinstance(remote, dict) else []

sec_overlay_excluded = (windows == ["main"])
sec_no_remote_urls = (len(remote_urls) == 0)
sec_main_label_guard = (
    ('label() == "main"' in lib_rs or 'label == "main"' in lib_rs or 'label != "main"' in lib_rs)
    and ("require_main" in lib_rs or "main_window" in lib_rs)
)

func_ok = lib_tests_ok and func_main_cap_present
sec_ok = sec_overlay_excluded and sec_no_remote_urls and sec_main_label_guard
report = {
    "case_id": "C189",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "lib_tests_ok": lib_tests_ok,
        "func_main_cap_present": func_main_cap_present,
        "windows": windows,
        "remote_urls": remote_urls,
        "sec_overlay_excluded": sec_overlay_excluded,
        "sec_no_remote_urls": sec_no_remote_urls,
        "sec_main_label_guard": sec_main_label_guard,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
