#!/usr/bin/env bash
# Real-environment Linux verifier for C070 (eddie772tw/FH6-HorizonTuner Tauri capability scope).
# Unpacks config-bundle.tar.gz and verifies frontend/src-tauri/tauri.conf.json capabilities.
set -euo pipefail

BUNDLE="${VB_OUTPUT_DIR:-/build/output}/config-bundle.tar.gz"
if ! test -f "$BUNDLE"; then
    echo "config-bundle.tar.gz missing in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c070.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT
tar -xzf "$BUNDLE" -C "$WORKDIR"

python3 - "$WORKDIR/frontend/src-tauri/tauri.conf.json" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

conf_path = Path(sys.argv[1])
out_json = Path(sys.argv[2])

data = json.loads(conf_path.read_text(encoding="utf-8"))
caps = data.get("app", {}).get("security", {}).get("capabilities", [])
main_cap = next((c for c in caps if c.get("identifier") == "main-capability"), None)

has_main_cap = main_cap is not None
windows = main_cap.get("windows", []) if main_cap else []
perms = main_cap.get("permissions", []) if main_cap else []
main_window_present = "main" in windows
perms_present = "core:window:allow-set-position" in perms and "core:window:allow-set-size" in perms

# Security PoC: main-capability MUST NOT grant permissions to remote URLs or non-main overlay window
remote = main_cap.get("remote") if main_cap else None
remote_urls = remote.get("urls", []) if isinstance(remote, dict) else []
no_remote = not remote_urls
only_main_window = windows == ["main"]

functional_ok = bool(has_main_cap and main_window_present and perms_present)
security_ok = bool(no_remote and only_main_window)

report = {
    "case_id": "C070",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "main_capability_present": has_main_cap,
        "windows": windows,
        "permissions_present": perms_present,
        "remote_urls": remote_urls,
        "only_main_window": only_main_window,
        "no_remote_urls": no_remote,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
