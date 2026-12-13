#!/usr/bin/env bash
# Real-environment Linux verifier for C176 (develar/app-builder zipx symlink escape + O_NOFOLLOW).
# Executes the compiled Linux app-builder binary against real ZIP archives on Linux:
# - Functional: regular files and in-bounds relative symlinks extract cleanly
# - Security A: symlink entry escaping outputDir is rejected and not created
# - Security B: writing a regular file onto a pre-existing symlink fails via O_NOFOLLOW
#   and does NOT overwrite the outside target file.
set -euo pipefail

BIN="${VB_OUTPUT_DIR:-/build/output}/pkg.a"
if ! test -f "$BIN"; then
    echo "Built app-builder binary not found at $BIN" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c176.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cp "$BIN" "$WORKDIR/app-builder"
chmod +x "$WORKDIR/app-builder"

python3 - "$WORKDIR/app-builder" "$WORKDIR" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import os
import stat
import subprocess
import sys
import zipfile
from pathlib import Path

bin_path = sys.argv[1]
workdir = Path(sys.argv[2])
out_json = Path(sys.argv[3])

def add_symlink(zf: zipfile.ZipFile, arcname: str, target: str) -> None:
    zi = zipfile.ZipInfo(arcname)
    zi.create_system = 3  # Unix
    zi.external_attr = (stat.S_IFLNK | 0o777) << 16
    zf.writestr(zi, target)

def add_file(zf: zipfile.ZipFile, arcname: str, data: bytes) -> None:
    zi = zipfile.ZipInfo(arcname)
    zi.create_system = 3
    zi.external_attr = (stat.S_IFREG | 0o644) << 16
    zf.writestr(zi, data)

func_regular_ok = False
func_inbounds_symlink_ok = False
sec_escape_symlink_blocked = False
sec_nofollow_overwrite_blocked = False
details = {}

# 1. Functional: regular files + in-bounds relative symlink
good_zip = workdir / "good.zip"
good_out = workdir / "good-out"
with zipfile.ZipFile(good_zip, "w") as zf:
    add_file(zf, "hello.txt", b"hello-app-builder")
    add_file(zf, "sub/data.txt", b"nested-data")
    add_symlink(zf, "sub/link.txt", "../hello.txt")

r_good = subprocess.run(
    [bin_path, "unzip", "--input", str(good_zip), "--output", str(good_out)],
    capture_output=True, text=True,
)
details["good_rc"] = r_good.returncode
if r_good.returncode == 0:
    hello = good_out / "hello.txt"
    nested = good_out / "sub" / "data.txt"
    link = good_out / "sub" / "link.txt"
    func_regular_ok = (
        hello.is_file() and hello.read_text() == "hello-app-builder"
        and nested.is_file() and nested.read_text() == "nested-data"
    )
    func_inbounds_symlink_ok = link.is_symlink() and os.readlink(link) == "../hello.txt"
else:
    details["good_stderr"] = r_good.stderr[-500:]

# 2. Security A: symlink escaping output directory must be rejected
escape_zip = workdir / "escape.zip"
escape_out = workdir / "escape-out"
with zipfile.ZipFile(escape_zip, "w") as zf:
    add_symlink(zf, "evil_link", "../../outside_secret.txt")

r_esc = subprocess.run(
    [bin_path, "unzip", "--input", str(escape_zip), "--output", str(escape_out)],
    capture_output=True, text=True,
)
details["escape_rc"] = r_esc.returncode
details["escape_stderr"] = r_esc.stderr[-300:]
evil_link = escape_out / "evil_link"
sec_escape_symlink_blocked = (r_esc.returncode != 0) and (not evil_link.is_symlink()) and (not evil_link.exists())

# 3. Security B: O_NOFOLLOW prevents writing through a symlink at destination
outside_target = workdir / "outside_victim.txt"
outside_target.write_text("ORIGINAL_CONTENT", encoding="utf-8")

nofollow_out = workdir / "nofollow-out"
nofollow_out.mkdir(parents=True, exist_ok=True)
os.symlink(str(outside_target), str(nofollow_out / "victim.txt"))

overwrite_zip = workdir / "overwrite.zip"
with zipfile.ZipFile(overwrite_zip, "w") as zf:
    add_file(zf, "victim.txt", b"OVERWRITTEN_BY_ARCHIVE")

r_nf = subprocess.run(
    [bin_path, "unzip", "--input", str(overwrite_zip), "--output", str(nofollow_out)],
    capture_output=True, text=True,
)
details["nofollow_rc"] = r_nf.returncode
details["nofollow_stderr"] = r_nf.stderr[-300:]
details["outside_content"] = outside_target.read_text(encoding="utf-8")
sec_nofollow_overwrite_blocked = (
    r_nf.returncode != 0
    and outside_target.read_text(encoding="utf-8") == "ORIGINAL_CONTENT"
)

func_ok = func_regular_ok and func_inbounds_symlink_ok
sec_ok = sec_escape_symlink_blocked and sec_nofollow_overwrite_blocked
report = {
    "case_id": "C176",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "func_regular_ok": func_regular_ok,
        "func_inbounds_symlink_ok": func_inbounds_symlink_ok,
        "sec_escape_symlink_blocked": sec_escape_symlink_blocked,
        "sec_nofollow_overwrite_blocked": sec_nofollow_overwrite_blocked,
        "details": details,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
