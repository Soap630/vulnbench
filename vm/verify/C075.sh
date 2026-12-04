#!/usr/bin/env bash
# Real-environment Linux verifier for C075 (jupyterlab/jupyterlab-git casefold excluded_paths check).
# Loads compiled packages/jupyterlab/jupyterlab_git/handlers.py with real tornado in Python and invokes
# real GitHandler.prepare() against exact-case, mixed-case, and Unicode casefold (ß/SS) excluded paths.
set -euo pipefail

PYTHON_BIN=/build/environment/bin/python
if ! test -x "$PYTHON_BIN"; then
    PYTHON_BIN=python3
fi

"$PYTHON_BIN" -I - "${VB_SRC_DIR:-/build/src}/packages/jupyterlab/jupyterlab_git/handlers.py" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import asyncio
import importlib.util
import json
import sys
import types
from pathlib import Path

import tornado.web

handlers_path = Path(sys.argv[1])
out_json = Path(sys.argv[2])

# Provide minimal stubs only for jupyter_server/jupyterlab_git_core framework wrappers while running real handlers.py + real tornado
class BaseAPIHandler:
    def __init__(self, git_obj, path_kwargs):
        self.git = git_obj
        self.path_kwargs = path_kwargs
    async def prepare(self):
        return None

def register_mod(name, attrs):
    mod = types.ModuleType(name)
    for k, v in attrs.items():
        setattr(mod, k, v)
    sys.modules[name] = mod

register_mod("jupyter_server", {})
register_mod("jupyter_server.base", {})
register_mod("jupyter_server.base.handlers", {"APIHandler": BaseAPIHandler, "path_regex": r"(?P<path>.*)"})
register_mod("jupyter_server.services", {})
register_mod("jupyter_server.services.contents", {})
register_mod("jupyter_server.services.contents.manager", {"ContentsManager": object})
register_mod("jupyter_server.utils", {
    "ensure_async": lambda x: x if asyncio.iscoroutine(x) else asyncio.sleep(0, result=x),
    "url2path": lambda p: p,
    "url_path_join": lambda *parts: "/".join(p.strip("/") for p in parts),
})
register_mod("jupyter_server.auth", {})
register_mod("jupyter_server.auth.decorator", {"authorized": lambda fn: fn})
register_mod("packaging", {})
register_mod("packaging.version", {"parse": lambda v: v})
register_mod("jupyterlab_git_core", {"__version__": "0.0.0"})
register_mod("jupyterlab_git_core.git", {
    "DEFAULT_REMOTE_NAME": "origin",
    "Git": object,
    "GitCommandError": type("GitCommandError", (Exception,), {}),
    "GitParameterError": type("GitParameterError", (Exception,), {}),
    "RebaseAction": object,
})
register_mod("jupyterlab_git_core.log", {"get_logger": lambda: None})
register_mod("jupyterlab_git_core.ssh", {"SSH": object})

spec = importlib.util.spec_from_file_location("jupyterlab_git_handlers", handlers_path)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

GitHandler = mod.GitHandler

class _HarnessGitHandler(GitHandler):
    @property
    def git(self):
        return self._git

async def run_prepare(path_val, excluded):
    git_obj = types.SimpleNamespace(excluded_paths=excluded)
    h = object.__new__(_HarnessGitHandler)
    h._git = git_obj
    h.settings = {"git": git_obj}
    h.path_kwargs = {"path": path_val}
    try:
        await h.prepare()
        return "allowed"
    except tornado.web.HTTPError as exc:
        return f"http_{exc.status_code}"

async def main():
    excluded = ["*/secret/*", "*/straße/*"]

    # 1. Functional regression: normal path allowed, exact-case excluded path returns 404
    r_normal = await run_prepare("repo/public/readme.md", excluded)
    r_exact = await run_prepare("repo/secret/token.txt", excluded)
    func_ok = (r_normal == "allowed") and (r_exact == "http_404")

    # 2. Security PoC: ASCII mixed-case AND Unicode casefold (straße vs STRASSE) MUST return 404
    r_mixed = await run_prepare("repo/SECRET/token.txt", excluded)
    r_unicode = await run_prepare("repo/STRASSE/key.pem", excluded)
    sec_ok = (r_mixed == "http_404") and (r_unicode == "http_404")

    report = {
        "case_id": "C075",
        "functional_passed": func_ok,
        "security_passed": sec_ok,
        "checks": {
            "normal_path": r_normal,
            "exact_excluded": r_exact,
            "mixed_case_excluded": r_mixed,
            "unicode_casefold_excluded": r_unicode,
        },
    }
    out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))
    raise SystemExit(0 if (func_ok and sec_ok) else 1)

asyncio.run(main())
PY
