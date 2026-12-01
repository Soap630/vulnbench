"""Grade inert component outputs and upstream package declarations."""
import hashlib
import json
from pathlib import Path

from batch8_checks import observe
from support import adapter, require

PROBES = Path(__file__).with_name("batch10_probes")


def delegation(root):
    target = "Notes/Agenda.txt"
    for platform in ("posix", "windows"):
        match = adapter("C074").load(root, platform)["match"]
        require(match(target, ["Notes/A*.txt"]), "Ordinary target")
        require(not match(target, ["notes/a*.txt"]), "Case-sensitive components")
        require(not match(target, ["*.txt"]), "Target depth")
        require(match(target, ["unused", "Notes/?genda.txt"]), "Alternative patterns")
        prefix = hashlib.sha256(target.encode()).hexdigest()[:12]
        require(match(target, prefixes=[prefix]) and not match(target, prefixes=["unmatched"]), "Hash prefixes")


def git_request(root):
    prepare = adapter("C075").load(root, "")["prepare"]
    for path, patterns, status in [
        ("strasse/Agenda", ["Straße/a*"], 404), ("Straße/Notes", ["STRASSE/n*"], 404), ("NOTES/Agenda", ["notes/*"], 404),
        ("media/cover", ["misc/*", "media/c*"], 404), ("media/cover", ["media/cap*"], 200),
        (None, ["*"], 200),
    ]:
        require(prepare(path, patterns) == (status, ["prepare"]), "Git request preparation")


def window_merge(root):
    vals = json.loads("\n".join(observe("C076", root, "cjs", PROBES)))
    require(vals[0] == {"title": "Child", "width": 600, "theme": {"font":"new"},
                        "webPreferences":{"defaultFontSize":16, "minimumFontSize":10, "openerId":17}},
            "Selective inheritance and explicit child values")
    require(vals[1] == {"defaultFontSize":13, "minimumFontSize":10}, "Parent preferences mutated")
    require(vals[2] == {"show":True, "webPreferences":{"defaultFontSize":13, "openerId":17}},
            "Empty child preferences")


def anki_media(root):
    media = adapter("C077").load(root, "")["media"]
    directives = {"default-src", "script-src", "connect-src", "object-src", "frame-src",
                  "child-src", "base-uri", "form-action"}
    expected = {key + " 'none'" for key in directives} | {"sandbox"}
    for filename, cache in (("notes.css", 10), ("diagram.png", 3600)):
        status, age, headers = media(filename)
        actual = {part.strip() for part in headers.get("Content-Security-Policy", "").split(";") if part.strip()}
        require(status == 200 and age == cache and actual == expected, "Collection response policy or cache")
    require(media("_addons/17/notes.css") == (200, 10, {}), "Registered add-on media")
    require(media("_addons/17/cover.png")[0] == 404 and media("missing.css")[0] == 404, "Missing or unregistered media")


def icon_text(root):
    rendered = json.loads("\n".join(observe("C078", root, "cjs", PROBES)))
    for (left, right), auto, quick in zip(rendered, ["art&amp;craft", "bx bx-plus", "bx bx-note"],
                                          ["art&amp;craft", "pen&#x2F;paper", "bx bx-note"], strict=True):
        require(f'class="icon {auto}"' in left and 'Agenda' in left, "Autocomplete icon and title")
        require(f'class="quick-search-item-icon {quick}"' in right and 'Agenda' in right, "Quick-search icon and title")


def http_dependency(root):
    case = "C079"
    repository = PROBES.parents[1]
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
                       "Café.txt|Café.txt|Café.txt|[Cafe\u0301.txt Cafe\u0301.txt Cafe\u0301.txt]"],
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
    lookup = adapter("C085").load(root, "")["lookup"]
    for name in ("/Agenda.txt", "\\Agenda.txt"):
        require(lookup(name) == (("", None), []), "Rooted names before resolution")
    for follow, operation in ((True, "absolute"), (False, "real")):
        result, calls = lookup("Notes.txt", follow)
        require(result == ("/public/Notes.txt", "metadata"), "Normal resource in second directory")
        require(calls == [(op, value) for directory in ("/first", "/public")
                          for op, value in ((operation, directory + "/Notes.txt"),
                                            (operation, directory), ("stat", directory + "/Notes.txt"))],
                "Configured path resolution and directory order")
    require(lookup("Absent.txt")[0] == ("", None), "Missing normal file")


def cipher_length(root):
    require(observe("C086", root, "cc", PROBES) == ["1"] * 6,
            "Representable cipher length, object error or repeated query")
