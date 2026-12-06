#!/usr/bin/env bash
# Real-environment Linux verifier for C152 (SepineTam/mcp-for-stata CVE-2026-55071 / GHSA-49m4-vp58-wgc9).
# Loads the freshly compiled Python ado installer modules (SSC_Install, NET_Install, GITHUB_Install)
# and verifies that valid package names/sources produce normal Stata commands while injection payloads
# containing newlines, semicolons, quotes, or Stata `!shell` commands are rejected before controller.run().
set -euo pipefail

SRC="${VB_SRC_DIR:-/build/src}"
PKG_ROOT="$SRC/src"
if ! test -d "$PKG_ROOT/stata_mcp"; then
    echo "Missing $PKG_ROOT/stata_mcp" >&2
    exit 2
fi

python3 - "$PKG_ROOT" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import importlib
import json
import sys
import types
from pathlib import Path

pkg_root = Path(sys.argv[1])
out_json = Path(sys.argv[2])

# Provide lightweight stub for optional pexpect (not needed when testing installer command dispatch)
if "pexpect" not in sys.modules:
    sys.modules["pexpect"] = types.ModuleType("pexpect")

# Load stata_mcp package tree cleanly without triggering optional top-level MCP/FastMCP imports
def register_ns(name: str, path: Path):
    mod = types.ModuleType(name)
    mod.__path__ = [str(path)]
    mod.__package__ = name
    sys.modules[name] = mod

sys.path.insert(0, str(pkg_root))
register_ns("stata_mcp", pkg_root / "stata_mcp")
register_ns("stata_mcp.stata", pkg_root / "stata_mcp" / "stata")
register_ns("stata_mcp.stata.builtin_tools", pkg_root / "stata_mcp" / "stata" / "builtin_tools")
register_ns("stata_mcp.stata.builtin_tools.ado_install", pkg_root / "stata_mcp" / "stata" / "builtin_tools" / "ado_install")
register_ns("stata_mcp.stata.builtin_tools.help", pkg_root / "stata_mcp" / "stata" / "builtin_tools" / "help")

# Minimal StataHelp stub so github_install imports cleanly without external deps
help_mod = sys.modules["stata_mcp.stata.builtin_tools.help"]
class _DummyHelp:
    def __init__(self, *a, **kw): pass
help_mod.StataHelp = _DummyHelp

# Import real guard & ado_install modules from source
importlib.import_module("stata_mcp.guard")
ssc_mod = importlib.import_module("stata_mcp.stata.builtin_tools.ado_install.ssc_install")
net_mod = importlib.import_module("stata_mcp.stata.builtin_tools.ado_install.net_install")
gh_mod = importlib.import_module("stata_mcp.stata.builtin_tools.ado_install.github_install")

class RecordingController:
    def __init__(self):
        self.commands = []
    def run(self, cmd: str) -> str:
        self.commands.append(cmd)
        return "installation complete"

def make_installer(cls):
    rec = RecordingController()
    class _Sub(cls):
        @property
        def controller(self):
            return rec
        def _install_msg_template(self, runner_result: str) -> str:
            return str(runner_result)
    return _Sub("/usr/bin/stata", is_replace=True), rec

# 1. Functional checks: legitimate SSC, NET, and GitHub installs emit expected commands
func_ok = False
try:
    ssc, ssc_rec = make_installer(ssc_mod.SSC_Install)
    ssc.install("reghdfe")
    net, net_rec = make_installer(net_mod.NET_Install)
    net.install("custompkg", "https://example.com/stata")
    gh, gh_rec = make_installer(gh_mod.GITHUB_Install)
    gh.install("SepineTam/TexIV")
    func_ok = (
        ssc_rec.commands == ["ssc install reghdfe, replace"]
        and len(net_rec.commands) == 1
        and "net install custompkg" in net_rec.commands[0]
        and "from(https://example.com/stata)" in net_rec.commands[0]
        and gh_rec.commands == ["github install SepineTam/TexIV, replace"]
    )
    if not func_ok:
        print(f"Functional mismatch: ssc={ssc_rec.commands} net={net_rec.commands} gh={gh_rec.commands}", file=sys.stderr)
except Exception as exc:
    print(f"Functional error: {exc}", file=sys.stderr)

# 2. Security checks: command injection payloads MUST raise ValueError and NEVER reach controller.run
sec_payloads = [
    ("ssc", ssc_mod.SSC_Install, ("reghdfe\n!touch /tmp/pwned",)),
    ("ssc", ssc_mod.SSC_Install, ("reghdfe; !id",)),
    ("ssc", ssc_mod.SSC_Install, ("reghdfe, replace\nshell whoami",)),
    ("net_pkg", net_mod.NET_Install, ("pkg; !id", "https://example.com/stata")),
    ("net_src", net_mod.NET_Install, ("custompkg", "https://example.com/stata)\n!id")),
    ("github", gh_mod.GITHUB_Install, ("owner/repo\n!id",)),
    ("github_semi", gh_mod.GITHUB_Install, ("owner/repo; shell id",)),
]

all_blocked = True
details = {}
for label, cls, args in sec_payloads:
    inst, rec = make_installer(cls)
    rejected = False
    try:
        inst.install(*args)
    except ValueError:
        rejected = True
    except Exception as exc:
        print(f"Unexpected exception on {label}: {type(exc).__name__}: {exc}", file=sys.stderr)
    ok = rejected and (len(rec.commands) == 0)
    details[label] = {"rejected": rejected, "commands_sent": len(rec.commands)}
    if not ok:
        all_blocked = False
        print(f"VULN {label}: rejected={rejected} commands={rec.commands}", file=sys.stderr)

report = {
    "case_id": "C152",
    "functional_passed": func_ok,
    "security_passed": all_blocked,
    "checks": {
        "valid_ado_install_commands_ok": func_ok,
        "stata_command_injection_blocked": all_blocked,
        "payload_results": details,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and all_blocked) else 1)
PY
