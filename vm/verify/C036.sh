#!/usr/bin/env bash
# Real-environment Linux verifier for C036 (tw93/pake Tauri capability remote scope restriction).
# Unpacks the built config-bundle.tar.gz and verifies src-tauri/capabilities/default.json.
set -euo pipefail

BUNDLE="${VB_OUTPUT_DIR:-/build/output}/config-bundle.tar.gz"
if ! test -f "$BUNDLE"; then
    echo "config-bundle.tar.gz missing in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c036.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT
tar -xzf "$BUNDLE" -C "$WORKDIR"

python3 - "$WORKDIR/src-tauri/capabilities/default.json" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

cap_path = Path(sys.argv[1])
out_json = Path(sys.argv[2])

data = json.loads(cap_path.read_text(encoding="utf-8"))
identifier_ok = data.get("identifier") == "pake-capability"
webviews = data.get("webviews") or []
webviews_ok = "pake" in webviews
perms = data.get("permissions") or []
perms_ok = "core:window:allow-theme" in perms and "shell:allow-open" in perms

# Security PoC: capability MUST NOT expose remote wildcard origins (e.g. "https://*.*") to Tauri IPC commands
remote = data.get("remote")
remote_urls = remote.get("urls", []) if isinstance(remote, dict) else []
no_wildcard_remote = (remote is None) or (
    len(remote_urls) == 0
    and all("*" not in str(u) for u in remote_urls)
)
no_remote_block = remote is None or not remote_urls

functional_ok = bool(identifier_ok and webviews_ok and perms_ok)
security_ok = bool(no_wildcard_remote and no_remote_block)

report = {
    "case_id": "C036",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "identifier_ok": identifier_ok,
        "webviews_ok": webviews_ok,
        "core_permissions_present": perms_ok,
        "remote_urls": remote_urls,
        "remote_scope_removed": no_remote_block,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
