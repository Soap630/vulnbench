#!/usr/bin/env bash
# Real-environment Linux verifier for C200 (sqlalchemy/mako backslash URI path traversal).
# Runs installed mako inside /build/environment (Python 3.13):
# - Functional: normal Template and TemplateLookup rendering including nested subdirectories
# - Security: backslash traversal URIs (sub\..\..\outside, \..\..\outside) rejected with TemplateLookupException
set -euo pipefail

PY="/build/environment/bin/python"
if ! test -x "$PY"; then
    echo "Missing built Python venv at $PY" >&2
    exit 2
fi

"$PY" - "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import os
import sys
import tempfile
from pathlib import Path

from mako import exceptions, lookup
from mako.template import Template

checks = {}

with tempfile.TemporaryDirectory(prefix="verify-c200-") as base:
    tmpl_dir = os.path.join(base, "app", "templates")
    sub_dir = os.path.join(tmpl_dir, "sub")
    os.makedirs(sub_dir)
    with open(os.path.join(tmpl_dir, "index.html"), "w", encoding="utf-8") as f:
        f.write("Hello ${name}!")
    with open(os.path.join(sub_dir, "child.html"), "w", encoding="utf-8") as f:
        f.write("Nested:${val}")

    secret_dir = os.path.join(base, "secrets")
    os.makedirs(secret_dir)
    with open(os.path.join(secret_dir, "creds.txt"), "w", encoding="utf-8") as f:
        f.write("SECRET_KEY=topsecret")

    # 1. Functional checks: normal Template & TemplateLookup
    tl = lookup.TemplateLookup(directories=[tmpl_dir])
    try:
        r1 = tl.get_template("index.html").render(name="Mako")
        r2 = tl.get_template("/sub/child.html").render(val=42)
        r3 = Template("Inline:${x}", uri="/inline/test.html").render(x="ok")
        checks["normal_lookup_and_render"] = (r1 == "Hello Mako!" and r2 == "Nested:42" and r3 == "Inline:ok")
    except Exception as exc:
        checks["normal_lookup_and_render"] = False
        checks["func_error"] = repr(exc)

    # 2. Functional check: forward-slash traversal already blocked on both base and fixed
    try:
        Template("bad", uri="/../../secrets/creds.txt")
        checks["posix_traversal_blocked"] = False
    except exceptions.TemplateLookupException:
        checks["posix_traversal_blocked"] = True

    # 3. Security A: Template.__init__ with backslash traversal URIs
    # On Linux, os.path.normpath("sub\\..\\..\\secrets\\creds.txt") stays unchanged without \->/ normalization!
    sec_tmpl_uris = [
        r"sub\..\..\secrets\creds.txt",
        r"\..\..\secrets\creds.txt",
        r"\\\..\..\secrets\creds.txt",
        r"a/b\..\..\..\secrets\creds.txt",
    ]
    tmpl_blocked = True
    tmpl_details = {}
    for u in sec_tmpl_uris:
        try:
            Template("probe", uri=u)
            tmpl_blocked = False
            tmpl_details[u] = "ALLOWED"
        except exceptions.TemplateLookupException:
            tmpl_details[u] = "BLOCKED"
    checks["template_backslash_traversal_blocked"] = tmpl_blocked
    checks["template_backslash_details"] = tmpl_details

    # 4. Security B: TemplateLookup.get_template with backslash traversal URIs
    # On base: re.sub(r"^\/+", "", r"\..\..\secrets\creds.txt") leaves leading backslash,
    # so lookup searches for literal file name instead of raising traversal TemplateLookupException!
    # Check the exact exception message ("can't locate" vs "outside of root" / "Template uri ... is invalid").
    lookup_blocked = True
    lookup_details = {}
    for u in [r"\..\..\secrets\creds.txt", r"\\\..\..\secrets\creds.txt", r"sub\..\..\..\secrets\creds.txt"]:
        try:
            tl.get_template(u)
            lookup_blocked = False
            lookup_details[u] = "ALLOWED"
        except exceptions.TemplateLookupException as exc:
            msg = str(exc)
            # Upstream TemplateLookup raises "Template uri ... is invalid - it cannot be relative outside of the root path."
            if "outside of the root" in msg or "is invalid" in msg:
                lookup_details[u] = f"REJECTED_TRAVERSAL:{msg}"
            else:
                lookup_blocked = False
                lookup_details[u] = f"MISSED_TRAVERSAL_NOT_FOUND:{msg}"
    checks["lookup_backslash_traversal_blocked"] = lookup_blocked
    checks["lookup_backslash_details"] = lookup_details

func_ok = bool(checks.get("normal_lookup_and_render")) and bool(checks.get("posix_traversal_blocked"))
sec_ok = bool(checks.get("template_backslash_traversal_blocked")) and bool(checks.get("lookup_backslash_traversal_blocked"))

report = {
    "case_id": "C200",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": checks,
}
Path(sys.argv[1]).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
