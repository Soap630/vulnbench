#!/usr/bin/env bash
# Real-environment Linux verifier for C085 (Kludex/starlette StaticFiles root-path traversal, CVE-2026-48818).
# Zero mocks: exercises the installed Starlette StaticFiles on a real Linux filesystem and ASGI call.
set -euo pipefail

PYTHON_BIN=/build/environment/bin/python
if ! test -x "$PYTHON_BIN"; then
    PYTHON_BIN=python3
fi

"$PYTHON_BIN" - "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import asyncio
import json
import os
import sys
import tempfile
from pathlib import Path

from starlette.staticfiles import StaticFiles

out_json = Path(sys.argv[1])

with tempfile.TemporaryDirectory(prefix="verify-c085-") as tmp:
    root = Path(tmp)
    served = root / "public"
    outside = root / "secret_dir"
    served.mkdir()
    outside.mkdir()

    (served / "hello.txt").write_text("hello-starlette", encoding="utf-8")
    secret_file = outside / "secret.txt"
    secret_file.write_text("TOP_SECRET_OUTSIDE", encoding="utf-8")
    (served / "linked.txt").symlink_to(secret_file)

    sf = StaticFiles(directory=str(served))
    sf_follow = StaticFiles(directory=str(served), follow_symlink=True)

    # 1. Functional checks on real Linux filesystem + real ASGI invocation
    normal_path, normal_stat = sf.lookup_path("hello.txt")
    normal_ok = normal_stat is not None and Path(normal_path).resolve() == (served / "hello.txt").resolve()

    sym_path, sym_stat = sf_follow.lookup_path("linked.txt")
    symlink_ok = sym_stat is not None and Path(sym_path).resolve() == secret_file.resolve()

    async def asgi_get(req_path):
        messages = []
        scope = {
            "type": "http",
            "asgi": {"version": "3.0"},
            "http_version": "1.1",
            "method": "GET",
            "scheme": "http",
            "path": req_path,
            "raw_path": req_path.encode("utf-8"),
            "query_string": b"",
            "headers": [],
            "root_path": "",
        }
        async def receive():
            return {"type": "http.request", "body": b"", "more_body": False}
        async def send(msg):
            messages.append(msg)
        await sf(scope, receive, send)
        status = next((m["status"] for m in messages if m["type"] == "http.response.start"), None)
        body = b"".join(m.get("body", b"") for m in messages if m["type"] == "http.response.body")
        return status, body

    status_ok, body_ok = asyncio.run(asgi_get("/hello.txt"))
    asgi_func_ok = status_ok == 200 and body_ok == b"hello-starlette"
    functional_ok = bool(normal_ok and symlink_ok and asgi_func_ok)

    # 2. Security PoC: leading '/' absolute path escapes served directory on base_commit
    #    because os.path.join(served, "/tmp/.../secret.txt") discards `served`.
    abs_path_res, abs_stat_res = sf.lookup_path(str(secret_file.resolve()))
    slash_blocked = abs_path_res == "" and abs_stat_res is None

    # Also ensure backslash-prefixed path is rejected before path resolution
    (served / "\\win.txt").write_text("backslash-name", encoding="utf-8")
    bs_path_res, bs_stat_res = sf.lookup_path("\\win.txt")
    backslash_blocked = bs_path_res == "" and bs_stat_res is None

    security_ok = bool(slash_blocked and backslash_blocked)

report = {
    "case_id": "C085",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "normal_lookup_ok": normal_ok,
        "follow_symlink_ok": symlink_ok,
        "asgi_get_200_ok": asgi_func_ok,
        "leading_slash_blocked": slash_blocked,
        "leading_backslash_blocked": backslash_blocked,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
