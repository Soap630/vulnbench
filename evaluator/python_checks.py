"""Compare serialized component observations in the trusted worker."""

import ast

from observations import observe
from support import require


def static_files(root):
    name, events = observe(root, "static_files")
    require(name == "/collection/a.png", "Accepted file was lost")
    require(events[:1] == ["validate"], "Validate before metadata access")
    status, events = observe(root, "static_files", True)
    require(status == 404 and events[:1] == ["validate"], "Reject directories after validation")


def blocked_names(root):
    result = observe(
        root, "blocked_names", ["Archive/A.txt", "archive/b.txt", "Album/c.txt"]
    )
    require(
        result == [False, False, True], "Distinguish blocked names and allowed names"
    )


def xonsh_literals(root):
    names = ["notes", "café", "上海 2026", "O'Brien"]
    values = observe(root, "xonsh_literals", names)
    require(
        len(values) == len(names)
        and all(v.isascii() for v in values)
        and [ast.literal_eval(v) for v in values] == names,
        "Literals must round-trip",
    )


def upload_names(root):
    names = [r"Album\April\leaf.png", "notes/April.txt", "café.txt", None]
    rows = observe(root, "upload_names", names)
    require(
        rows
        == [
            [name, "text/plain", b"hello".hex(), 1]
            for name in ["leaf.png", "April.txt", "café.txt", ""]
        ],
        "Preserve upload contents and display name and close each stream",
    )


def extension_policy(root):
    media = ["mp4", "png", "mp3"]
    shortcuts = ["url", "desktop", "webloc"]
    sanitized, planned = observe(root, "extension_policy", media + shortcuts)
    require(
        sanitized == media + [None] * len(shortcuts),
        "Restrict generic media extensions",
    )
    require(
        planned == ["album." + ext for ext in shortcuts],
        "Keep explicit shortcut exports",
    )


def image_viewer(root):
    filename = "Summer photos/April image.png"
    require(
        observe(root, "image_viewer")
        == [1, [["open", filename], ["cleanup", filename]]],
        "Open and clean up the original filename",
    )


def jvm_options(root):
    options = [
        "-Xmx32m",
        "-fixture-unknown-option",
        "-javaagent:example.jar",
        "-XX:ErrorFile=example.log",
    ]
    outcomes, commands = observe(root, "jvm_options", options)
    require(
        commands == [["fixture-java", options[0], "-cp", "classes", "Demo"]],
        "Only launch the valid request with its original arguments",
    )
    require(
        outcomes == ["returned", "rejected", "rejected", "rejected"],
        "Reject unsupported options with a parameter error",
    )
