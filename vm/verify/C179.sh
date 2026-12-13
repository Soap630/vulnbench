#!/usr/bin/env bash
# Real-environment Linux verifier for C179 (SepineTam/mcp-for-stata log_file_name command injection).
# Loads StataDo from compiled source and executes against a real recording Linux Stata CLI wrapper:
# - Functional: valid log_file_name ('analysis_01') invokes CLI cleanly and writes expected log command
# - Security: Stata command injection payload and '../' traversal payload in log_file_name raise ValueError
#   before invoking Stata CLI.
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
if ! test -f "$SRC/src/stata_mcp/stata/stata_do/do.py"; then
    echo "Missing src/stata_mcp/stata/stata_do/do.py under $SRC" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c179.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

# Real Linux executable acting as Stata CLI that records every command piped to stdin
cat > "$WORKDIR/fake-stata" <<'SH'
#!/usr/bin/env bash
cat > "$VB_STATA_RECORD_FILE"
exit 0
SH
chmod +x "$WORKDIR/fake-stata"

python3 - "$SRC" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import importlib.util
import json
import os
import sys
import types
from pathlib import Path

src = Path(sys.argv[1])
workdir = Path(sys.argv[2])
out_json = Path(sys.argv[3])

# Minimal parent package scaffolding so relative import `from ...utils import get_nowtime` works offline
for pkg_name, pkg_path in [
    ("stata_mcp", src / "src" / "stata_mcp"),
    ("stata_mcp.stata", src / "src" / "stata_mcp" / "stata"),
    ("stata_mcp.stata.stata_do", src / "src" / "stata_mcp" / "stata" / "stata_do"),
]:
    mod = types.ModuleType(pkg_name)
    mod.__path__ = [str(pkg_path)]
    sys.modules[pkg_name] = mod

utils_mod = types.ModuleType("stata_mcp.utils")
utils_mod.get_nowtime = lambda: "20260101_000000"
sys.modules["stata_mcp.utils"] = utils_mod

do_path = src / "src" / "stata_mcp" / "stata" / "stata_do" / "do.py"
spec = importlib.util.spec_from_file_location("stata_mcp.stata.stata_do.do", do_path)
do_mod = importlib.util.module_from_spec(spec)
sys.modules["stata_mcp.stata.stata_do.do"] = do_mod
spec.loader.exec_module(do_mod)

StataDo = do_mod.StataDo

log_dir = workdir / "logs"
log_dir.mkdir(parents=True, exist_ok=True)
sample_do = workdir / "sample.do"
sample_do.write_text('display "hello"\n', encoding="utf-8")

record_file = workdir / "recorded.do"
os.environ["VB_STATA_RECORD_FILE"] = str(record_file)

runner = StataDo(
    stata_cli=str(workdir / "fake-stata"),
    log_file_path=log_dir,
    is_unix=True,
)

func_valid_ok = False
func_default_ok = False
sec_injection_blocked = False
sec_traversal_blocked = False
details = {}

# 1. Functional A: valid alphanumeric log_file_name
try:
    if record_file.exists():
        record_file.unlink()
    res = runner.execute_dofile(sample_do, log_file_name="analysis_01.v1")
    recorded = record_file.read_text(encoding="utf-8") if record_file.exists() else ""
    func_valid_ok = (
        isinstance(res, dict)
        and res.get("text") == log_dir / "analysis_01.v1.log"
        and "analysis_01.v1.log" in recorded
    )
    details["func_valid_res"] = str(res)
except Exception as e:
    details["func_valid_err"] = repr(e)

# 2. Functional B: default log_file_name (None -> get_nowtime())
try:
    if record_file.exists():
        record_file.unlink()
    res = runner.execute_dofile(sample_do, log_file_name=None)
    func_default_ok = isinstance(res, dict) and res.get("text") == log_dir / "20260101_000000.log"
except Exception as e:
    details["func_default_err"] = repr(e)

# 3. Security A: Stata command injection via quotes + newline + !shell
try:
    if record_file.exists():
        record_file.unlink()
    payload = 'evil", replace\n!touch /tmp/pwn_c179\n//'
    try:
        runner.execute_dofile(sample_do, log_file_name=payload)
        details["injection_recorded"] = record_file.read_text(encoding="utf-8") if record_file.exists() else ""
        sec_injection_blocked = False
    except ValueError as ve:
        sec_injection_blocked = not record_file.exists()
        details["injection_err"] = str(ve)
except Exception as e:
    details["injection_unexpected"] = repr(e)

# 4. Security B: Path traversal via ../escape
try:
    if record_file.exists():
        record_file.unlink()
    try:
        runner.execute_dofile(sample_do, log_file_name="../../escaped")
        sec_traversal_blocked = False
    except ValueError as ve:
        sec_traversal_blocked = not record_file.exists()
        details["traversal_err"] = str(ve)
except Exception as e:
    details["traversal_unexpected"] = repr(e)

func_ok = func_valid_ok and func_default_ok
sec_ok = sec_injection_blocked and sec_traversal_blocked

report = {
    "case_id": "C179",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_valid_ok": func_valid_ok,
        "func_default_ok": func_default_ok,
        "sec_injection_blocked": sec_injection_blocked,
        "sec_traversal_blocked": sec_traversal_blocked,
        "details": details,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
