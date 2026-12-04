#!/usr/bin/env bash
# Real-environment Linux verifier for C060 (FlowiseAI/Flowise removal of unsafe AirtableAgent & CSVAgent).
# Inspects the built config-bundle.tar.gz and live source tree to confirm both deprecated agents and pyodide are removed.
set -euo pipefail

BUNDLE="${VB_OUTPUT_DIR:-/build/output}/config-bundle.tar.gz"
if ! test -f "$BUNDLE"; then
    echo "config-bundle.tar.gz missing in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

python3 - "${VB_SRC_DIR:-/build/src}" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json, sys
from pathlib import Path

src = Path(sys.argv[1])
out_json = Path(sys.argv[2])

pkg_path = src / "packages" / "components" / "package.json"
index_path = src / "packages" / "components" / "src" / "index.ts"
airtable_path = src / "packages" / "components" / "nodes" / "agents" / "AirtableAgent" / "AirtableAgent.ts"
csv_path = src / "packages" / "components" / "nodes" / "agents" / "CSVAgent" / "CSVAgent.ts"

pkg = json.loads(pkg_path.read_text(encoding="utf-8"))
deps = pkg.get("dependencies", {})
index_txt = index_path.read_text(encoding="utf-8")

# 1. Functional regression: components package manifest and index entrypoint remain intact with core deps
pkg_valid = pkg.get("name") == "flowise-components" and "langchain" in deps
index_valid = "export *" in index_txt
other_agents_exist = (src / "packages" / "components" / "nodes" / "agents").is_dir()

# 2. Security PoC: vulnerable AirtableAgent, CSVAgent, and pyodide dependency must be removed
airtable_removed = not airtable_path.exists()
csv_removed = not csv_path.exists()
pyodide_removed = "pyodide" not in deps

functional_ok = bool(pkg_valid and index_valid and other_agents_exist)
security_ok = bool(airtable_removed and csv_removed and pyodide_removed)

report = {
    "case_id": "C060",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "pkg_valid": pkg_valid,
        "index_valid": index_valid,
        "other_agents_exist": other_agents_exist,
        "airtable_agent_removed": airtable_removed,
        "csv_agent_removed": csv_removed,
        "pyodide_dep_removed": pyodide_removed,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
