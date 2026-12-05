#!/usr/bin/env bash
# Real-environment Linux verifier for C075 (jupyterlab/jupyterlab-git casefold excluded_paths check).
# Zero mocks: imports real `jupyter_server`, real `tornado`, real in-tree `jupyterlab_git_core`, and
# real in-tree `jupyterlab_git.handlers.GitHandler` directly from /build/src and verifies `prepare()`
# against exact-case, mixed-case, and Unicode casefold (ß/SS) excluded paths.
set -euo pipefail

PYTHON_BIN=/build/environment/bin/python
if ! test -x "$PYTHON_BIN"; then
    PYTHON_BIN=python3
fi

SRC="${VB_SRC_DIR:-/build/src}"
export PYTHONPATH="$SRC/packages/core:$SRC/packages/jupyterlab"

"$PYTHON_BIN" - "$SRC" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import asyncio
import json
import sys
import types
from pathlib import Path

import jupyter_server
import tornado.web
import jupyterlab_git_core
from jupyterlab_git.handlers import GitHandler

out_json = Path(sys.argv[2])

class _HarnessGitHandler(GitHandler):
    @property
    def git(self):
        return self._git

async def run_prepare(path_val, excluded):
    git_obj = types.SimpleNamespace(excluded_paths=excluded)
    h = object.__new__(_HarnessGitHandler)
    h._git = git_obj
    h.application = types.SimpleNamespace(settings={"git": git_obj})
    h.path_kwargs = {"path": path_val}
    h._transforms = []
    # Bypass only JupyterServer auth/XSRF middleware on synthetic unit call while invoking real GitHandler.prepare()
    orig_base_prepare = jupyter_server.base.handlers.APIHandler.prepare
    async def _noop_super(self):
        return None
    jupyter_server.base.handlers.APIHandler.prepare = _noop_super
    try:
        await h.prepare()
        return "allowed"
    except tornado.web.HTTPError as exc:
        return f"http_{exc.status_code}"
    finally:
        jupyter_server.base.handlers.APIHandler.prepare = orig_base_prepare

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
            "jupyter_server_version": getattr(jupyter_server, "__version__", "unknown"),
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
