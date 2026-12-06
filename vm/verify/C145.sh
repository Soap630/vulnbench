#!/usr/bin/env bash
# Real-environment Linux verifier for C145 (streamlit/streamlit CVE-2026-33682).
# Imports real component_file_utils.py (and path_security.py when patched) in Linux Python 3.13
# and tests normal relative component file resolution vs UNC/drive/backslash/null-byte paths.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
WORKDIR=$(mktemp -d /tmp/verify-c145.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

python3 - "$SRC" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import importlib.util
import json
import sys
import types
from pathlib import Path

src = Path(sys.argv[1])
work = Path(sys.argv[2])
out_json = Path(sys.argv[3])

# Create minimal streamlit namespace package to import component_file_utils + path_security cleanly
st_pkg = types.ModuleType("streamlit")
st_pkg.__path__ = [str(src / "lib" / "streamlit")]
sys.modules["streamlit"] = st_pkg

logger_mod = types.ModuleType("streamlit.logger")
import logging
logger_mod.get_logger = lambda name: logging.getLogger(name)
sys.modules["streamlit.logger"] = logger_mod

web_pkg = types.ModuleType("streamlit.web")
web_pkg.__path__ = [str(src / "lib" / "streamlit" / "web")]
sys.modules["streamlit.web"] = web_pkg
srv_pkg = types.ModuleType("streamlit.web.server")
srv_pkg.__path__ = [str(src / "lib" / "streamlit" / "web" / "server")]
sys.modules["streamlit.web.server"] = srv_pkg

# Load path_security if present
ps_file = src / "lib/streamlit/path_security.py"
if ps_file.is_file():
    spec_ps = importlib.util.spec_from_file_location("streamlit.path_security", ps_file)
    ps_mod = importlib.util.module_from_spec(spec_ps)
    sys.modules["streamlit.path_security"] = ps_mod
    spec_ps.loader.exec_module(ps_mod)

cfu_file = src / "lib/streamlit/web/server/component_file_utils.py"
spec = importlib.util.spec_from_file_location("streamlit.web.server.component_file_utils", cfu_file)
cfu = importlib.util.module_from_spec(spec)
sys.modules["streamlit.web.server.component_file_utils"] = cfu
spec.loader.exec_module(cfu)

comp_root = work / "component"
(comp_root / "sub").mkdir(parents=True)
valid_file = comp_root / "sub" / "index.html"
valid_file.write_text("<h1>ok</h1>", encoding="utf-8")

# 1. Functional: normal relative path resolves inside comp_root
res_valid = cfu.build_safe_abspath(str(comp_root), "sub/index.html")
func_ok = res_valid is not None and Path(res_valid).resolve() == valid_file.resolve()

# 2. Security: UNC path, forward-slash UNC, Windows drive prefix, backslash-rooted, null byte
# On Linux base_commit, os.path.join(comp_root, r"\\server\share") or "C:foo" resolves INSIDE comp_root
# (since Linux treats '\\' and 'C:' as literal filename chars!), so build_safe_abspath returns a non-None path!
# After the fix, is_unsafe_path_pattern rejects ALL of them BEFORE os.path.realpath() and returns None!
unsafe_inputs = [
    r"\\attacker\share\file.js",
    "//attacker/share/file.js",
    "C:foo/bar.js",
    r"C:\Windows\win.ini",
    "sub/index.html\x00.txt",
]
results = {}
for inp in unsafe_inputs:
    try:
        r = cfu.build_safe_abspath(str(comp_root), inp)
        results[repr(inp)] = (r is None)
    except ValueError:
        # Null byte may raise ValueError in os.path.realpath on base, wait - handle cleanly:
        # On patched, is_unsafe_path_pattern catches \x00 BEFORE realpath and returns None!
        results[repr(inp)] = False

sec_ok = all(results.values())
report = {
    "case_id": "C145",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "valid_component_path_ok": func_ok,
        "unsafe_paths_rejected": results,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
