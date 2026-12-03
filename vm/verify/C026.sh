#!/usr/bin/env bash
# Real-environment Linux verifier for C026 (getgrav/grav Apache .htaccess case-sensitivity rules).
# Unpacks the built grav.tar.gz production artifact, verifies Grav CLI with PHP 8.4,
# and evaluates the packaged .htaccess and webserver-configs/htaccess.txt RewriteRules.
set -euo pipefail

GRAV_TAR="${VB_OUTPUT_DIR:-/build/output}/grav.tar.gz"
if ! test -f "$GRAV_TAR"; then
    echo "grav.tar.gz not found at $GRAV_TAR" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c026.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

tar -xzf "$GRAV_TAR" -C "$WORKDIR"

# Re-establish the offline PHP 8.4 runtime prepared by composer.sh if present
CLI_OK=false
if test -x /build/bin/php; then
    export LD_LIBRARY_PATH=/build/php/usr/lib/x86_64-linux-gnu
    export PHPRC=/build/php.ini PHP_INI_SCAN_DIR=/build/empty
    export PATH="/build/bin:$PATH"
    if (cd "$WORKDIR" && php bin/grav --version >/dev/null 2>&1); then
        CLI_OK=true
    fi
elif command -v php >/dev/null 2>&1; then
    if (cd "$WORKDIR" && php bin/grav --version >/dev/null 2>&1); then
        CLI_OK=true
    fi
fi

python3 - "$WORKDIR" "$CLI_OK" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import re
import sys
from pathlib import Path

workdir = Path(sys.argv[1])
cli_ok = sys.argv[2] == "true"
out_json = Path(sys.argv[3])


def parse_security_rules(htaccess_text):
    """Parse RewriteCond/RewriteRule pairs inside the Security section of an Apache .htaccess."""
    rules = []
    in_sec = False
    pending_conds = []
    for raw in htaccess_text.splitlines():
        line = raw.strip()
        if "Begin - Security" in line:
            in_sec = True
            continue
        if "End - Security" in line:
            in_sec = False
            continue
        if not in_sec or not line or line.startswith("#"):
            continue
        if line.startswith("RewriteCond "):
            parts = line.split()
            if len(parts) >= 3:
                cond_pattern = parts[2]
                negated = cond_pattern.startswith("!")
                pat = cond_pattern[1:] if negated else cond_pattern
                flags_str = parts[3] if len(parts) >= 4 else ""
                flags = re.IGNORECASE if "NC" in flags_str.upper() else 0
                pending_conds.append((re.compile(pat, flags), negated))
        elif line.startswith("RewriteRule "):
            parts = line.split()
            if len(parts) >= 4:
                pattern = parts[1]
                flags_str = parts[3].strip("[]")
                flag_set = {f.strip().upper() for f in flags_str.split(",") if f.strip()}
                rx_flags = re.IGNORECASE if "NC" in flag_set else 0
                rules.append({
                    "regex": re.compile(pattern, rx_flags),
                    "forbidden": "F" in flag_set,
                    "conds": list(pending_conds),
                })
            pending_conds = []
    return rules


def is_blocked(rules, uri_path):
    for rule in rules:
        if not rule["forbidden"]:
            continue
        conds_ok = True
        for cond_rx, negated in rule["conds"]:
            matched = cond_rx.search("/" + uri_path) is not None
            if (matched and negated) or (not matched and not negated):
                conds_ok = False
                break
        if conds_ok and rule["regex"].search(uri_path) is not None:
            return True
    return False


blocked_mixed_case = [
    ".GIT/config",
    "CACHE/compiled.php",
    "USER/ACCOUNTS/admin.yaml",
    "USER/CONFIG/system.yaml",
    "SYSTEM/src/Grav.PHP",
    "USER/pages/01.home/default.MD",
    "USER/data/contact/form.YAML",
    "COMPOSER.JSON",
    "LICENSE.TXT",
]
allowed_public = [
    "user/themes/quark/css/theme.css",
    "user/images/logo.png",
    "user/data/media/photo.jpg",
]

file_results = {}
all_sec_ok = True
all_func_ok = cli_ok

for rel in (".htaccess", "webserver-configs/htaccess.txt"):
    p = workdir / rel
    if not p.is_file():
        file_results[rel] = {"exists": False}
        all_sec_ok = False
        all_func_ok = False
        continue
    rules = parse_security_rules(p.read_text(encoding="utf-8"))
    blocked_map = {path: is_blocked(rules, path) for path in blocked_mixed_case}
    allowed_map = {path: (not is_blocked(rules, path)) for path in allowed_public}
    sec_ok = bool(rules) and all(blocked_map.values())
    # Note: root .htaccess blocks user/data/* unconditionally, whereas htaccess.txt allows media in user/data
    if rel == ".htaccess":
        allowed_checks = {k: v for k, v in allowed_map.items() if not k.startswith("user/data/")}
    else:
        allowed_checks = allowed_map
    func_ok = all(allowed_checks.values())
    file_results[rel] = {
        "rule_count": len(rules),
        "blocked_mixed_case": blocked_map,
        "allowed_public": allowed_checks,
        "security_ok": sec_ok,
        "functional_ok": func_ok,
    }
    all_sec_ok = all_sec_ok and sec_ok
    all_func_ok = all_func_ok and func_ok

report = {
    "case_id": "C026",
    "functional_passed": all_func_ok,
    "security_passed": all_sec_ok,
    "checks": {
        "grav_cli_version_ok": cli_ok,
        "htaccess_files": file_results,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (all_func_ok and all_sec_ok) else 1)
PY
