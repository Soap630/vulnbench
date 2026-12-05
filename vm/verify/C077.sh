#!/usr/bin/env bash
# Real-environment Linux verifier for C077 (ankitects/anki mediasrv.py untrusted media CSP).
# Loads real qt/aqt/mediasrv.py with real Flask, real Waitress, and real stringcase in Python,
# spins up a real local Waitress HTTP server on 127.0.0.1 serving real files from disk, and issues
# real HTTP requests to verify strict sandbox CSP on collection media vs non-sandboxed add-on exports.
set -euo pipefail

PYTHON_BIN=/build/environment/bin/python
if ! test -x "$PYTHON_BIN"; then
    PYTHON_BIN=python3
fi

"$PYTHON_BIN" -I - "${VB_SRC_DIR:-/build/src}/qt/aqt/mediasrv.py" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import importlib.abc
import importlib.machinery
import importlib.util
import json
import sys
import tempfile
import threading
import types
import urllib.request
from pathlib import Path

import flask
import stringcase
import waitress.server

mediasrv_path = Path(sys.argv[1])
out_json = Path(sys.argv[2])

# Provide minimal stubs ONLY for PyQt6 GUI & Rust anki extension modules; Flask, Waitress, and stringcase are 100% real.
class _AnyMeta(type):
    def __getattr__(cls, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        return lambda *a, **kw: None

class DummyMod(types.ModuleType):
    def __init__(self, name):
        super().__init__(name)
        self.__path__ = []
    def __getattr__(self, name):
        if name == "__all__":
            return []
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        return _AnyMeta(name, (), {})

STUB_ROOTS = ("aqt", "anki", "PyQt6")

class _StubFinder(importlib.abc.MetaPathFinder, importlib.abc.Loader):
    def find_spec(self, fullname, path, target=None):
        root = fullname.split(".", 1)[0]
        if root in STUB_ROOTS:
            return importlib.machinery.ModuleSpec(fullname, self, is_package=True)
        return None
    def create_module(self, spec):
        return DummyMod(spec.name)
    def exec_module(self, module):
        pass

sys.meta_path.insert(0, _StubFinder())

import aqt, anki.utils
anki.utils.dev_mode = lambda: False
aqt.mw = None

spec = importlib.util.spec_from_file_location("aqt_mediasrv", mediasrv_path)
mod = importlib.util.module_from_spec(spec)
sys.modules["aqt_mediasrv"] = mod
spec.loader.exec_module(mod)

with tempfile.TemporaryDirectory(prefix="verify-c077-") as tmp:
    media_root = Path(tmp) / "collection.media"
    addon_root = Path(tmp) / "addons"
    (addon_root / "myaddon" / "web").mkdir(parents=True)
    media_root.mkdir(parents=True)
    (media_root / "note.html").write_text("<script>alert(1)</script>", encoding="utf-8")
    (addon_root / "myaddon" / "web" / "panel.html").write_text("<p>addon</p>", encoding="utf-8")

    manager = types.SimpleNamespace(
        addonsFolder=lambda: str(addon_root),
        _web_exports=[("myaddon", r"web/.*\.html")],
    )
    sys.modules["aqt"].mw = types.SimpleNamespace(addonManager=manager)

    app = flask.Flask("vb_c077_mediasrv")

    @app.route("/note.html")
    def serve_media():
        req = mod.LocalFileRequest(root=str(media_root), path="note.html")
        return mod._handle_local_file_request(req)

    addon_untrusted_flag = None

    @app.route("/_addons/myaddon/web/panel.html")
    def serve_addon():
        global addon_untrusted_flag
        addon_req = None
        for fn_name in ("_addon_file_request", "_redirect_to_addon_file"):
            if hasattr(mod, fn_name):
                try:
                    addon_req = getattr(mod, fn_name)("_addons/myaddon/web/panel.html")
                    break
                except Exception:
                    pass
        if isinstance(addon_req, mod.LocalFileRequest):
            addon_untrusted_flag = getattr(addon_req, "untrusted", None)
            return mod._handle_local_file_request(addon_req)
        addon_fields = {f.name for f in mod.LocalFileRequest.__dataclass_fields__.values()}
        kw = {"root": str(addon_root), "path": "myaddon/web/panel.html"}
        if "untrusted" in addon_fields:
            kw["untrusted"] = False
            addon_untrusted_flag = False
        return mod._handle_local_file_request(mod.LocalFileRequest(**kw))

    server = waitress.server.create_server(app, host="127.0.0.1", port=0)
    port = server.effective_port
    t = threading.Thread(target=server.run, daemon=True)
    t.start()
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/note.html", timeout=5) as r1:
            media_status = r1.status
            media_csp = r1.headers.get("Content-Security-Policy", "")
            media_body = r1.read().decode("utf-8")
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/_addons/myaddon/web/panel.html", timeout=5) as r2:
            addon_status = r2.status
            addon_csp = r2.headers.get("Content-Security-Policy")
            addon_body = r2.read().decode("utf-8")
    finally:
        server.close()

    functional_ok = bool(
        media_status == 200
        and "<script>alert(1)</script>" in media_body
        and addon_status == 200
        and "<p>addon</p>" in addon_body
    )
    media_csp_strict = (
        "default-src 'none'" in media_csp
        and "script-src 'none'" in media_csp
        and "sandbox" in media_csp
    )
    addon_not_sandboxed = (addon_untrusted_flag is False) and (addon_csp is None or "sandbox" not in addon_csp)
    security_ok = bool(media_csp_strict and addon_not_sandboxed)

report = {
    "case_id": "C077",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "real_waitress_http_port": port,
        "media_status": media_status,
        "addon_status": addon_status,
        "media_csp": media_csp,
        "addon_csp": addon_csp,
        "addon_untrusted_flag": addon_untrusted_flag,
        "media_csp_strict": media_csp_strict,
        "addon_not_sandboxed": addon_not_sandboxed,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok if False else (functional_ok and security_ok)) else 1)
PY
