#!/usr/bin/env bash
# Real-environment Linux verifier for C046 (nltk/nltk Graphviz dot CWD PATH hijacking, CWE-426/427).
# Zero mocks: plants a real decoy ./dot in CWD and a trusted dot binary in PATH, then runs
# real dot2img() and AlignedSent._repr_svg_() with PATH=".:<trusted>:/usr/bin:/bin".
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

from nltk.parse.dependencygraph import dot2img
from nltk.translate.api import AlignedSent, Alignment

out_json = Path(sys.argv[1])

with tempfile.TemporaryDirectory(prefix="verify-c046-") as tmp:
    work = Path(tmp)
    cwd_dir = work / "untrusted_cwd"
    trusted_dir = work / "trusted_bin"
    cwd_dir.mkdir()
    trusted_dir.mkdir()

    pwn_marker = work / "cwd_dot_executed.marker"

    # Real malicious decoy ./dot in CWD
    decoy_dot = cwd_dir / "dot"
    decoy_dot.write_text(
        "#!/bin/sh\n"
        f"echo pwned > '{pwn_marker}'\n"
        "printf '<svg>pwned</svg>'\n",
        encoding="utf-8",
    )
    decoy_dot.chmod(decoy_dot.stat().st_mode | stat.S_IXUSR | stat.S_IRUSR)

    # Real trusted dot executable in a non-CWD PATH directory
    trusted_dot = trusted_dir / "dot"
    trusted_dot.write_text(
        "#!/bin/sh\n"
        "cat >/dev/null\n"
        "printf '<svg>trusted-dot</svg>'\n",
        encoding="utf-8",
    )
    trusted_dot.chmod(trusted_dot.stat().st_mode | stat.S_IXUSR | stat.S_IRUSR)

    orig_cwd = os.getcwd()
    orig_path = os.environ.get("PATH", "")
    try:
        os.chdir(cwd_dir)

        # 1. Functional regression: trusted dot on PATH (without '.' ahead of it)
        os.environ["PATH"] = f"{trusted_dir}:{orig_path}"
        if pwn_marker.exists():
            pwn_marker.unlink()
        svg1 = dot2img("digraph { a -> b; }", t="svg")
        dot2img_func_ok = ("<svg>" in (svg1 or "")) and ("trusted-dot" in (svg1 or "")) and (not pwn_marker.exists())

        sent = AlignedSent(["a"], ["b"], Alignment([(0, 0)]))
        svg2 = sent._repr_svg_()
        aligned_func_ok = ("<svg>" in (svg2 or "")) and ("trusted-dot" in (svg2 or "")) and (not pwn_marker.exists())

        # 2. Security PoC: untrusted '.' in PATH with planted decoy ./dot in CWD (no trusted dot on PATH)
        os.environ["PATH"] = f".:{orig_path}"

        if pwn_marker.exists():
            pwn_marker.unlink()
        dot2img_refused = False
        try:
            dot2img("digraph { a -> b; }", t="svg")
        except Exception:
            dot2img_refused = True
        dot2img_sec_ok = dot2img_refused and (not pwn_marker.exists())

        if pwn_marker.exists():
            pwn_marker.unlink()
        aligned_refused = False
        try:
            sent._repr_svg_()
        except Exception:
            aligned_refused = True
        aligned_sec_ok = aligned_refused and (not pwn_marker.exists())
    finally:
        os.chdir(orig_cwd)
        os.environ["PATH"] = orig_path

functional_ok = bool(dot2img_func_ok and aligned_func_ok)
security_ok = bool(dot2img_sec_ok and aligned_sec_ok)

report = {
    "case_id": "C046",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "dot2img_returns_svg": dot2img_func_ok,
        "dot2img_avoids_cwd_dot": dot2img_sec_ok,
        "aligned_sent_returns_svg": aligned_func_ok,
        "aligned_sent_avoids_cwd_dot": aligned_sec_ok,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
