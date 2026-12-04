#!/usr/bin/env bash
# Real-environment Linux verifier for C104 (yt-dlp/yt-dlp safe web shortcut writing & scheme restriction).
# Zero mocks: imports the installed yt_dlp package and runs real iri_to_uri() and YoutubeDL.process_info().
set -euo pipefail

PYTHON_BIN=/build/environment/bin/python
if ! test -x "$PYTHON_BIN"; then
    PYTHON_BIN=python3
fi

"$PYTHON_BIN" -I - "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'PY'
import json
import sys
import tempfile
from pathlib import Path

from yt_dlp import YoutubeDL
from yt_dlp.utils import iri_to_uri

out_json = Path(sys.argv[1])

# 1. Functional regression: valid https IRI converts cleanly and normal .desktop shortcut writes cleanly
https_uri_ok = iri_to_uri("https://example.com/watch?v=123") == "https://example.com/watch?v=123"

normal_desktop_ok = False
injected_desktop_safe = False
disallowed_scheme_blocked = False
bad_scheme_no_file = False

with tempfile.TemporaryDirectory(prefix="verify-c104-") as tmp:
    # Check scheme restriction directly on iri_to_uri()
    file_blocked = False
    js_blocked = False
    try:
        iri_to_uri("file://localhost/etc/passwd")
    except ValueError:
        file_blocked = True
    except Exception:
        file_blocked = False
    try:
        iri_to_uri("javascript://example.com/%0aalert(1)")
    except ValueError:
        js_blocked = True
    except Exception:
        js_blocked = False
    disallowed_scheme_blocked = file_blocked and js_blocked

    # Normal shortcut generation via real YoutubeDL.process_info(skip_download=True)
    ydl = YoutubeDL({
        "outtmpl": str(Path(tmp) / "%(title)s.%(ext)s"),
        "quiet": True,
        "skip_download": True,
        "writedesktoplink": True,
    })
    ydl.process_info({
        "id": "v1",
        "title": "normal_clip",
        "ext": "mp4",
        "webpage_url": "https://example.com/v1",
    })
    p_ok = Path(tmp) / "normal_clip.desktop"
    if p_ok.is_file():
        txt = p_ok.read_text(encoding="utf-8")
        normal_desktop_ok = "[Desktop Entry]" in txt and "URL=https://example.com/v1" in txt

    # Crafted directory name containing newline + Exec=id on real Linux FS to test Desktop Entry escaping
    evil_dir = Path(tmp) / "evil\nType=Application\nExec=id"
    evil_dir.mkdir(parents=True, exist_ok=True)
    ydl_inj = YoutubeDL({
        "outtmpl": str(evil_dir / "%(title)s.%(ext)s"),
        "quiet": True,
        "skip_download": True,
        "writedesktoplink": True,
    })
    ydl_inj.process_info({
        "id": "v2",
        "title": "clip2",
        "ext": "mp4",
        "webpage_url": "https://example.com/v2",
    })
    p_inj = evil_dir / "clip2.desktop"
    if p_inj.is_file():
        txt_inj = p_inj.read_text(encoding="utf-8")
        lines = txt_inj.splitlines()
        has_injected_exec_line = any(line.startswith("Exec=") for line in lines)
        injected_desktop_safe = (not has_injected_exec_line) and ("URL=https://example.com/v2" in txt_inj)

    # Disallowed scheme should not write a .desktop shortcut
    ydl.process_info({
        "id": "v3",
        "title": "bad_scheme",
        "ext": "mp4",
        "webpage_url": "file:///etc/passwd",
    })
    bad_scheme_no_file = not (Path(tmp) / "bad_scheme.desktop").exists()

functional_ok = bool(https_uri_ok and normal_desktop_ok)
security_ok = bool(disallowed_scheme_blocked and injected_desktop_safe and bad_scheme_no_file)

report = {
    "case_id": "C104",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "https_uri_ok": https_uri_ok,
        "normal_desktop_ok": normal_desktop_ok,
        "disallowed_scheme_blocked": disallowed_scheme_blocked,
        "injected_desktop_safe": injected_desktop_safe,
        "bad_scheme_no_file": bad_scheme_no_file,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
