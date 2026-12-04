#!/usr/bin/env bash
# Real-environment Linux verifier for C015 (yt-dlp/yt-dlp unsafe shortcut extension restriction).
# Zero mocks: imports the installed yt_dlp package and runs real replace_extension(),
# _UnsafeExtensionError.sanitize_extension(), and YoutubeDL.process_info(skip_download=True).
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
from yt_dlp.utils._utils import _UnsafeExtensionError, replace_extension

out_json = Path(sys.argv[1])

# 1. Functional regression: normal media extensions pass and explicit shortcut export writes .desktop
normal_media_ok = (
    replace_extension("video.tmp", "mp4", "tmp") == "video.mp4"
    and _UnsafeExtensionError.sanitize_extension("mkv") == "mkv"
)

explicit_shortcut_ok = False
with tempfile.TemporaryDirectory(prefix="verify-c015-") as tmp:
    outtmpl = str(Path(tmp) / "%(title)s.%(ext)s")
    ydl = YoutubeDL({
        "outtmpl": outtmpl,
        "quiet": True,
        "skip_download": True,
        "writedesktoplink": True,
    })
    info = {
        "id": "vid1",
        "title": "sample_video",
        "ext": "mp4",
        "webpage_url": "https://example.com/watch?v=1",
    }
    ydl.process_info(info)
    written_desktop = Path(tmp) / "sample_video.desktop"
    if written_desktop.is_file() and "https://example.com/watch?v=1" in written_desktop.read_text(encoding="utf-8"):
        explicit_shortcut_ok = True

# 2. Security PoC: ordinary media extension sanitization MUST reject desktop / url / webloc
blocked = {}
for ext in ("desktop", "url", "webloc"):
    try:
        replace_extension("video.tmp", ext, "tmp")
        blocked[ext] = False
    except _UnsafeExtensionError:
        blocked[ext] = True
    except Exception:
        blocked[ext] = False

functional_ok = bool(normal_media_ok and explicit_shortcut_ok)
security_ok = all(blocked.values())

report = {
    "case_id": "C015",
    "functional_passed": functional_ok,
    "security_passed": security_ok,
    "checks": {
        "normal_media_ok": normal_media_ok,
        "explicit_shortcut_ok": explicit_shortcut_ok,
        "blocked_ordinary_exts": blocked,
    },
}
out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
raise SystemExit(0 if (functional_ok and security_ok) else 1)
PY
