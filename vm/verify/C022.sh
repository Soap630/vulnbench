#!/usr/bin/env bash
# Real-environment Linux verifier for C022 (nltk/nltk CVE-2026-12841 per-call JVM options).
# Zero mocks: installs a real executable probe binary on disk and spawns real Linux subprocesses via nltk.internals.java.
set -euo pipefail

PYTHON_BIN=/build/environment/bin/python
if ! test -x "$PYTHON_BIN"; then
    PYTHON_BIN=python3
fi

"$PYTHON_BIN" - "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import os
import stat
import sys
import tempfile
from pathlib import Path

from nltk import internals

out_json = Path(sys.argv[1])

with tempfile.TemporaryDirectory(prefix="verify-c022-") as tmp:
    work = Path(tmp)
    marker = work / "spawned.marker"
    fake_java = work / "java"
    # Real OS executable (not a Python mock): prints argv and touches marker if spawned.
    fake_java.write_text(
        "#!/bin/sh\n"
        f"echo spawned > '{marker}'\n"
        "printf '%s\\n' \"$@\"\n",
        encoding="utf-8",
    )
    fake_java.chmod(fake_java.stat().st_mode | stat.S_IXUSR | stat.S_IRUSR)

    internals.config_java(bin=str(fake_java), options=["-Xmx128m"])

    # 1. Functional regression: safe per-call option (-Xmx256m) actually executes the binary
    #    and preserves option and command argument order.
    stdout, _ = internals.java(
        ["demo.Main", "arg1"],
        classpath="/tmp/app.jar",
        stdout="pipe",
        stderr="pipe",
        options=["-Xmx256m"],
    )
    argv_lines = stdout.decode("utf-8").splitlines()
    functional_ok = (
        marker.is_file()
        and argv_lines == ["-Xmx256m", "-cp", "/tmp/app.jar", "demo.Main", "arg1"]
    )

    # 2. Security PoC: dangerous per-call options must raise ValueError BEFORE spawning any process.
    dangerous_cases = [
        ("javaagent", ["-javaagent:/tmp/evil.jar"]),
        ("xx_onerror", ["-XX:OnError=/bin/sh"]),
        ("argfile", ["@/tmp/args.txt"]),
        ("system_prop", ["-Djava.rmi.server.codebase=http://evil/"]),
    ]
    per_case = {}
    for label, opts in dangerous_cases:
        if marker.exists():
            marker.unlink()
        raised_value_error = False
        try:
            internals.java(
                ["demo.Main"],
                classpath="/tmp/app.jar",
                stdout="pipe",
                stderr="pipe",
                options=opts,
            )
        except ValueError:
            raised_value_error = True
        except Exception:
            raised_value_error = False
        per_case[label] = {
            "raised_value_error": raised_value_error,
            "process_spawned": marker.exists(),
            "blocked": raised_value_error and not marker.exists(),
        }

    security_ok = all(item["blocked"] for item in per_case.values())

report = {
    "case_id": "C022",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "safe_per_call_xmx_executes": functional_ok,
        "dangerous_per_call_options": per_case,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
