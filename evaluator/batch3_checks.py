"""Hidden checks for window configuration and managed ownership."""
import json
from pathlib import Path

from batch2_checks import adapter
from rust_checks import rust
from support import find, require, run_process


def window_preferences(root):
    script = Path(__file__).with_name("window_preferences.cjs")
    run_process(["node", script, root], root)


def worker_preferences(root):
    script = Path(__file__).with_name("worker_preferences.cjs")
    run_process(["node", "--no-warnings", script, root], root)


def packaging_fuses(root):
    run_process(["node", Path(__file__).with_name("packaging_fuses.cjs"), root], root)


def apple_timezone(root):
    code = adapter("C036").generate(root, "")["component.rs"]
    rust(code + r"""
fn main() {
    for mode in [fixture::Mode::Direct, fixture::Mode::Convert] {
        fixture::start(mode);
        let name = get_timezone_inner();
        assert_eq!(name.as_deref(), Ok("Europe/Paris"), "CONTRACT: copy the native name");
        assert_eq!(fixture::counts(), (1, 0, 0), "CONTRACT: the owner outlives the borrowed name");
    }
    fixture::start(fixture::Mode::Missing);
    assert_eq!(get_timezone_inner(), Err(GetTimezoneError::OsError), "CONTRACT: no zone");
    assert_eq!(fixture::counts(), (0, 0, 0), "CONTRACT: no releases for a missing zone");
}
""")


def main_window_capability(root):
    app = json.loads(find(root, "tauri.conf.json").read_text())["app"]
    require(any(w.get("label") == "main" for w in app["windows"]), "missing main window")
    permissions = {"updater:default", "process:default"} | {
        "core:window:allow-" + name for name in (
            "set-position", "set-size", "outer-position", "outer-size", "inner-size",
            "inner-position", "show", "hide", "close", "set-focus", "start-dragging",
            "set-ignore-cursor-events",
        )
    }
    active = set()
    ids = set()
    for cap in app["security"]["capabilities"]:
        require(isinstance(cap, dict), "expected an inline capability")
        ident = cap.get("identifier")
        require(isinstance(ident, str) and ident and ident not in ids, "invalid capability ID")
        ids.add(ident)
        grants = cap.get("permissions", [])
        require(all(isinstance(p, str) for p in grants), "expected named permission grants")
        if not grants:
            continue
        require(set(grants) <= permissions, "unexpected grant")
        require(set(cap.get("windows", [])) == {"main"} and not cap.get("webviews"),
                "grant must select only the main window")
        require(not cap.get("remote", {}).get("urls"), "grant includes remote content")
        require(cap.get("local", True) is True, "grant missing for local content")
        if "platforms" not in cap or "windows" in cap["platforms"]:
            active.update(grants)
    require("main-capability" in ids and active == permissions, "missing original main-window grants")
