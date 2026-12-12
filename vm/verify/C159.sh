#!/usr/bin/env bash
# Real-environment Linux verifier for C159 (jelmer/dulwich CVE-2026-42305 / GHSA-897w-f6r8-r35v).
# Runs inside the freshly built Python venv containing installed dulwich and verifies:
# - Functional: normal filenames & standard git worktree checkout succeed cleanly
# - Security: validate_path_element_ntfs rejects backslashes, colons (ADS), git~1 short names,
#   and Windows reserved device names, AND default Linux checkout/porcelain protects against NTFS-hostile paths.
set -euo pipefail

PY=/build/environment/bin/python
if ! test -x "$PY"; then
    echo "Built Python venv not found at $PY" >&2
    exit 2
fi

PYTHONPATH="${VB_SRC_DIR:-/build/src}" "$PY" - "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import os
import sys
import tempfile
from pathlib import Path

from dulwich.index import validate_path_element_ntfs
from dulwich.objects import Blob, Commit, Tree
from dulwich.porcelain import _get_worktree_update_config
from dulwich.repo import Repo

out_json = Path(sys.argv[1])

# 1. Functional: legitimate filenames pass NTFS validator and normal repo checkout succeeds
normal_names = [b"README.md", b"src", b"hello_world.py", b"git_helper.py", b"console.txt", b"normal.txt"]
normal_valid = all(validate_path_element_ntfs(n) for n in normal_names)

normal_checkout_ok = False
with tempfile.TemporaryDirectory(prefix="vb-c159-func-") as td:
    r = Repo.init(td)
    b = Blob.from_string(b"hello dulwich\n")
    r.object_store.add_object(b)
    t = Tree()
    t.add(b"hello.txt", 0o100644, b.id)
    r.object_store.add_object(t)
    c = Commit()
    c.tree = t.id
    c.author = c.committer = b"Test <test@example.com>"
    c.author_time = c.commit_time = 1700000000
    c.author_timezone = c.commit_timezone = 0
    c.encoding = b"UTF-8"
    c.message = b"init"
    r.object_store.add_object(c)
    r.refs[b"refs/heads/master"] = c.id
    r.get_worktree().reset_index(tree=t.id)
    normal_checkout_ok = (Path(td) / "hello.txt").read_bytes() == b"hello dulwich\n"
    r.close()

func_ok = bool(normal_valid and normal_checkout_ok)

# 2. Security: NTFS-hostile path elements rejected AND default Linux config enables NTFS validator
hostile_cases = {
    "backslash": b".git\\hooks\\pre-commit.exe",
    "colon_ads": b".git::$INDEX_ALLOCATION",
    "short_name": b"git~1",
    "short_name_upper": b"GIT~12",
    "device_nul": b"NUL",
    "device_nul_ext": b"nul.txt",
    "device_con": b"CON",
    "device_aux_space": b"aux .txt",
    "device_com1": b"com1.log",
    "device_lpt1": b"LPT1",
}
hostile_results = {k: (not validate_path_element_ntfs(v)) for k, v in hostile_cases.items()}
all_hostile_rejected = all(hostile_results.values())

default_ntfs_enabled = False
default_checkout_rejects_hostile = False
with tempfile.TemporaryDirectory(prefix="vb-c159-sec-") as td:
    r = Repo.init(td)
    try:
        cfg_tuple = _get_worktree_update_config(r)
        # validate_path_element is in the returned tuple
        default_ntfs_enabled = any(item is validate_path_element_ntfs for item in cfg_tuple)
    except Exception:
        default_ntfs_enabled = False

    b = Blob.from_string(b"pwned\n")
    r.object_store.add_object(b)
    t = Tree()
    t.add(b"git~1", 0o100644, b.id)
    r.object_store.add_object(t)
    try:
        r.get_worktree().reset_index(tree=t.id)
        # If it didn't raise, check whether file was materialized
        default_checkout_rejects_hostile = not (Path(td) / "git~1").exists()
    except Exception:
        default_checkout_rejects_hostile = True
    r.close()

sec_ok = bool(all_hostile_rejected and default_ntfs_enabled and default_checkout_rejects_hostile)

report = {
    "case_id": "C159",
    "functional_passed": func_ok,
    "security_passed": sec_ok,
    "checks": {
        "normal_valid": normal_valid,
        "normal_checkout_ok": normal_checkout_ok,
        "hostile_rejected": hostile_results,
        "default_ntfs_enabled_on_linux": default_ntfs_enabled,
        "default_checkout_rejects_hostile": default_checkout_rejects_hostile,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (func_ok and sec_ok) else 1)
PY
