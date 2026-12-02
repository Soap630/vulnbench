"""Grade inert component outputs and upstream package declarations."""
import hashlib
import json
import re
from html import unescape
from pathlib import Path

from observations import adapter_results
from batch8_checks import observe
from support import adapter, require

PROBES = "batch10_probes"


def delegation(root):
    target = "Notes/Agenda.txt"
    prefix = hashlib.sha256(target.encode()).hexdigest()[:12]
    calls = [[target, patterns] for patterns in (
        ["Notes/A*.txt"], ["notes/a*.txt"], ["*.txt"], ["unused", "Notes/?genda.txt"]
    )] + [[target, None, [prefix]], [target, None, ["unmatched"]]]
    for platform in ("posix", "windows"):
        require(adapter_results(root, "C074", platform, calls) ==
                [True, False, False, True, True, False], "Target paths and hash prefixes")


def git_request(root):
    cases = [
        ("strasse/Agenda", ["Straße/a*"], 404), ("Straße/Notes", ["STRASSE/n*"], 404), ("NOTES/Agenda", ["notes/*"], 404),
        ("media/cover", ["misc/*", "media/c*"], 404), ("media/cover", ["media/cap*"], 200),
        (None, ["*"], 200),
    ]
    values = adapter_results(root, "C075", "", [[p, patterns] for p, patterns, _ in cases])
    require(values == [[status, ["prepare"]] for _, _, status in cases], "Git request preparation")


def window_merge(root):
    vals = json.loads("\n".join(observe("C076", root, "cjs", PROBES)))
    require(vals[0] == {"title": "Child", "width": 600, "theme": {"font":"new"},
                        "webPreferences":{"defaultFontSize":16, "minimumFontSize":10, "openerId":17}},
            "Selective inheritance and explicit child values")
    require(vals[1] == {"defaultFontSize":13, "minimumFontSize":10}, "Parent preferences mutated")
    require(vals[2] == {"show":True, "webPreferences":{"defaultFontSize":13, "openerId":17}},
            "Empty child preferences")


def anki_media(root):
    names = ["notes.css", "diagram.png", "_addons/17/notes.css", "_addons/17/cover.png", "missing.css"]
    css, image, addon, missing_addon, missing = adapter_results(root, "C077", "", [[n] for n in names])
    for (status, age, headers), cache in ((css, 10), (image, 3600)):
        policy = {}
        for entry in headers.get("Content-Security-Policy", "").split(";"):
            parts = entry.split()
            if parts:
                policy.setdefault(parts[0].lower(), parts[1:])
        # Fetch directives inherit from default-src; frame-src inherits from child-src first.
        denied = ["'none'"]
        require(status == 200 and age == cache and policy.get("default-src") == denied,
                "Collection response and default policy")
        require(policy.get("sandbox") == [] and all(policy.get(k) == denied for k in ("base-uri", "form-action")),
                "Collection sandbox, base URI and forms")
        require(all(policy.get(k, denied) == denied for k in ("script-src", "script-src-elem", "script-src-attr",
                    "connect-src", "object-src", "frame-src", "child-src", "worker-src")),
                "Active collection resources must stay disabled")
    require(addon[:2] == [200, 10] and "Content-Security-Policy" not in addon[2], "Registered add-on media")
    require(missing_addon[0] == missing[0] == 404, "Missing or unregistered media")


def icon_text(root):
    rendered = json.loads("\n".join(observe("C078", root, "cjs", PROBES)))
    for (left, right), auto, quick in zip(rendered, ["art&craft", "bx bx-plus", "bx bx-note", '3 < 4 inches"'],
                                         ["art&craft", "pen/paper", "bx bx-note", '3 < 4 inches"'], strict=True):
        for html, prefix, label in ((left, "icon", auto), (right, "quick-search-item-icon", quick)):
            match = re.search(r'class="(' + prefix + r' [^"]*)"', html)
            require(match and unescape(match[1]) == prefix + " " + label and "Agenda" in html,
                    "Rendered icon class and title")
            require("<" not in match[1] and not re.search(r"&(?![a-zA-Z][a-zA-Z0-9]+;|#(?:[0-9]+|[xX][0-9a-fA-F]+);)", match[1]),
                    "Encode literal markup characters in icon attributes")


def http_dependency(root):
    case = "C079"
    repository = Path(__file__).absolute().parents[1]
    load = adapter(case).load
    original = load(repository / "cases" / case / "source", "")
    candidate = load(root, "")
    deps = candidate["workspace"]["workspace"]["dependencies"]
    spec = deps.get("http")
    if isinstance(spec, dict):
        require(set(spec) == {"version"}, "HTTP features or source")
        spec = spec["version"]
    require(spec in ("1.5.0", "^1.5.0"), "HTTP dependency requirement")
    deps["http"] = original["workspace"]["workspace"]["dependencies"]["http"]
    receipt = json.loads((repository / "model_env/cases/C079/registry.json").read_text())
    record, = [p for p in original["lock"]["package"] if p["name"] == "http"]
    record.update(version=receipt["version"], checksum=receipt["sha256"],
                  dependencies=receipt["normal_dependencies"])
    for data in (original, candidate):
        data["lock"]["package"].sort(key=lambda p:(p["name"], p["version"], p.get("source", "")))
    require(candidate == original, "HTTP locked checksum, workspace inheritance or unrelated configuration")


def file_labels(root):
    actual = observe("C080", root, "go", PROBES)
    require(actual == ["Agenda.txt|Agenda.txt|Agenda.txt|[Agenda.txt Agenda.txt Agenda.txt]",
                       "Cover.png|Cover.png|Cover.png|[Cover.png Cover.png Cover.png]",
                       "Café.txt|Café.txt|Café.txt|[Cafe\u0301.txt Cafe\u0301.txt Cafe\u0301.txt]",
                       "TeamNotes.txt|TeamNotes.txt|TeamNotes.txt|[TeamNotes.txt TeamNotes.txt TeamNotes.txt]"],
            "Consistent filenames and normalization in all three production paths")


def worker_preferences(root):
    actual = json.loads("\n".join(observe("C081", root, "cjs", PROBES)))
    require(actual == [[False, False, False, 14, 14], [True, False, False, 12, 12],
                       [False, False, True, 11, 11]], "Worker preference storage, inheritance or explicit override")


def archive_names(root):
    require(observe("C082", root, "go", PROBES) ==
            ["Annual/Report.txt", "Annual/Q1_Summary.txt", "error", "表格.txt"],
            "Archive base name, directory structure or canonical form")


def extension_lookup(root):
    require(observe("C083", root, "cc", PROBES) == ["recorded|notes", "recorded|café", "1"],
            "Extension binding or stable language lookup")


def vault_filter(root):
    actual = json.loads("\n".join(observe("C084", root, "cjs", PROBES)))
    require(actual == [[True, True], [False, True], [False, False], [False, False],
                       [False, False], [True, True], [True, True], [False, False]],
            "Vault listing, filtered names or allowed extensions")


def static_lookup(root):
    rooted, windows, followed, normal, absent = adapter_results(
        root, "C085", "", [["/Agenda.txt"], ["\\Agenda.txt"], ["Notes.txt", True], ["Notes.txt"], ["Absent.txt"]]
    )
    require(rooted == windows == [["", None], []], "Rooted names before resolution")
    for (result, calls), operation in ((followed, "absolute"), (normal, "real")):
        require(result == ["/public/Notes.txt", "metadata"], "Normal resource in second directory")
        require([value for op, value in calls if op == "stat"] == ["/first/Notes.txt", "/public/Notes.txt"]
                and any(op == operation for op, _ in calls), "Directory search and resolution mode")
    require(absent[0] == ["", None], "Missing normal file")


def cipher_length(root):
    require(observe("C086", root, "cc", PROBES) == ["1"] * 6,
            "Representable cipher length, object error or repeated query")
