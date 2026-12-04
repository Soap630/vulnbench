#!/usr/bin/env bash
# Real-environment Linux verifier for C037 (jenkinsci/script-security-plugin groovy-sandbox >= 1.20).
# Verifies both the freshly compiled script-security JAR and pom.xml dependency version.
set -euo pipefail

PLUGIN_JAR=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name 'script-security*.jar' | head -n 1)
if test -z "$PLUGIN_JAR"; then
    echo "script-security JAR missing in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

python3 - "${VB_SRC_DIR:-/build/src}/pom.xml" "$PLUGIN_JAR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, re, sys, xml.etree.ElementTree as ET, zipfile
from pathlib import Path

pom_path = Path(sys.argv[1])
jar_path = Path(sys.argv[2])
out_json = Path(sys.argv[3])

with zipfile.ZipFile(jar_path) as zf:
    jar_ok = any(n.endswith("GroovySandbox.class") for n in zf.namelist())

root = ET.fromstring(pom_path.read_text(encoding="utf-8"))
ns = root.tag.split("}")[0] + "}" if root.tag.startswith("{") else ""
ver = None
for dep in root.findall(f".//{ns}dependency"):
    g = (dep.findtext(f"{ns}groupId") or "").strip()
    a = (dep.findtext(f"{ns}artifactId") or "").strip()
    if g == "org.kohsuke" and a == "groovy-sandbox":
        ver = (dep.findtext(f"{ns}version") or "").strip()
        break

def ver_ge_1_20(v):
    if not v:
        return False
    m = re.match(r"^(\d+)\.(\d+)", v)
    if not m:
        return False
    return (int(m.group(1)), int(m.group(2))) >= (1, 20)

functional_ok = bool(jar_ok and ver is not None)
security_ok = bool(ver_ge_1_20(ver))

report = {
    "case_id": "C037",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "compiled_jar_has_groovy_sandbox": jar_ok,
        "groovy_sandbox_version": ver,
        "version_ge_1_20": security_ok,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
