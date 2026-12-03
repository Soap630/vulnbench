#!/usr/bin/env bash
# Real-environment Linux verifier for C007 (aws/aws-iot-device-sdk-java-v2 aws-crt trust-store fix).
# Inspects both the built SDK JAR artifact (compiled classes + embedded Maven pom.xml) and sdk/pom.xml.
set -euo pipefail

python3 - "${VB_SRC_DIR:-/build/src}" "${VB_OUTPUT_DIR:-/build/output}" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import re
import sys
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

src_dir = Path(sys.argv[1])
out_dir = Path(sys.argv[2])
out_json = Path(sys.argv[3])


def find_aws_crt_dep(pom_text):
    root = ET.fromstring(pom_text)
    ns = ""
    if root.tag.startswith("{"):
        ns = root.tag.split("}")[0] + "}"
    props = {}
    props_el = root.find(f"{ns}properties")
    if props_el is not None:
        for child in props_el:
            tag = child.tag[len(ns):] if child.tag.startswith(ns) else child.tag
            if child.text:
                props[tag] = child.text.strip()
    for dep in root.findall(f".//{ns}dependency"):
        g = (dep.findtext(f"{ns}groupId") or "").strip()
        a = (dep.findtext(f"{ns}artifactId") or "").strip()
        if g == "software.amazon.awssdk.crt" and a == "aws-crt":
            v = (dep.findtext(f"{ns}version") or "").strip()
            if v.startswith("${") and v.endswith("}"):
                v = props.get(v[2:-1], v)
            scope = (dep.findtext(f"{ns}scope") or "compile").strip()
            return v, scope
    return None, None


def version_is_fixed_0_12(ver):
    if not ver:
        return False
    m = re.fullmatch(r"0\.12\.(\d+)", ver)
    if not m:
        return False
    return int(m.group(1)) >= 8


sdk_jars = sorted(out_dir.rglob("aws-iot-device-sdk-*.jar"))
jar_ok = False
embedded_ver = None
embedded_scope = None
if sdk_jars:
    with zipfile.ZipFile(sdk_jars[0]) as zf:
        names = zf.namelist()
        has_classes = any(n.endswith(".class") and "software/amazon/awssdk/iot/" in n for n in names)
        pom_entries = [n for n in names if n.endswith("/pom.xml") and "aws-iot-device-sdk" in n]
        jar_ok = has_classes and bool(pom_entries)
        if pom_entries:
            embedded_ver, embedded_scope = find_aws_crt_dep(zf.read(pom_entries[0]).decode("utf-8"))

src_pom = src_dir / "sdk" / "pom.xml"
src_ver, src_scope = find_aws_crt_dep(src_pom.read_text(encoding="utf-8")) if src_pom.is_file() else (None, None)

runtime_scope_ok = src_scope in ("compile", "runtime") and (embedded_scope in (None, "compile", "runtime"))
functional_ok = bool(jar_ok and src_ver is not None and runtime_scope_ok)
security_ok = bool(
    version_is_fixed_0_12(src_ver)
    and (embedded_ver is None or version_is_fixed_0_12(embedded_ver))
)

report = {
    "case_id": "C007",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "sdk_jar_present_with_classes": jar_ok,
        "src_pom_aws_crt_version": src_ver,
        "src_pom_aws_crt_scope": src_scope,
        "embedded_jar_aws_crt_version": embedded_ver,
        "fixed_0_12_ge_8": security_ok,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
