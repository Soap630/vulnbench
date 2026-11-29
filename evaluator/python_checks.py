"""Run Python production methods with in-memory platform/service adapters."""

import ast
import asyncio
import functools
import io
import os
import re
from pathlib import Path, PurePosixPath
from types import SimpleNamespace as NS
from unittest.mock import AsyncMock, Mock

from support import definitions, find, require, source


def static_files(root):
    events = []

    class Parent:
        def validate_absolute_path(self, root, name):
            events.append("validate")
            return name

    def isdir(path):
        events.append("metadata")
        return False

    path_api = NS(
        realpath=lambda s: s,
        isdir=isdir,
        exists=lambda p: False,
        commonpath=os.path.commonpath,
    )
    env = dict(tornado=NS(web=NS(StaticFileHandler=Parent)), os=NS(path=path_api))
    cls = definitions(
        find(root, "app_static_file_handler.py"), {"AppStaticFileHandler"}, env
    )["AppStaticFileHandler"]
    require(
        cls().validate_absolute_path("/collection", "/collection/a.png")
        == "/collection/a.png",
        "Accepted file was lost",
    )
    require(
        events and events[0] == "validate",
        "Framework validation must precede metadata access",
    )


def blocked_names(root):
    env = definitions(
        find(root, "utils.py"),
        {"is_allowed_file", "abspath", "is_in_or_equal"},
        dict(Path=Path, os=os),
    )
    check = env["is_allowed_file"]
    for name, allowed in [
        ("Archive/A.txt", False),
        ("archive/b.txt", False),
        ("Album/c.txt", True),
    ]:
        answer, _ = check(
            Path("/library") / name, ["/library/Archive"], ["/library"], []
        )
        require(
            answer == allowed,
            "Case-equivalent blocked names and ordinary allowed names must be distinguished",
        )


def xonsh_literals(root):
    cls = definitions(
        find(root, "__init__.py"), {"XonshActivator"}, dict(ViaTemplateActivator=object)
    )["XonshActivator"]
    for name in ["notes", "café", "上海 2026", "O'Brien"]:
        literal = cls.quote(name)
        require(
            literal.isascii() and ast.literal_eval(literal) == name,
            "Generated literal must round-trip independently of source encoding",
        )


def upload_names(root):
    make = definitions(
        find(root, "upload_files.py"),
        {"create_file_upload", "_sanitize_filename"},
        dict(
            MultiPartParser=NS(),
            BytesIO=io.BytesIO,
            Path=Path,
            PurePosixPath=PurePosixPath,
            SmallFileUpload=lambda *a: a,
        ),
    )["create_file_upload"]
    for origin, expected in [
        (r"Album\April\leaf.png", "leaf.png"),
        ("notes/April.txt", "April.txt"),
        ("café.txt", "café.txt"),
        (None, ""),
    ]:
        upload = NS(
            read=AsyncMock(side_effect=[b"hello", b""]),
            close=AsyncMock(),
            filename=origin,
            content_type="text/plain",
        )
        result = asyncio.run(make(upload))
        require(
            result == (expected, "text/plain", b"hello"),
            "Uploaded display name or content was lost",
        )
        upload.close.assert_awaited_once()


def extension_policy(root):
    media = NS(
        video=["mp4"],
        audio=["mp3"],
        manifests=[],
        storyboards=[],
        subtitles=[],
        thumbnails=["png"],
    )
    helpers = definitions(
        find(root, "_utils.py"),
        {"_UnsafeExtensionError", "_change_extension"},
        dict(MEDIA_EXTENSIONS=media, os=os),
    )
    cls = helpers["_UnsafeExtensionError"]
    for ext in ["mp4", "png", "mp3"]:
        require(
            cls.sanitize_extension(ext) == ext,
            "Normal media extension must remain available",
        )
    for ext in ["url", "desktop", "webloc"]:
        try:
            cls.sanitize_extension(ext)
        except cls:
            continue
        require(False, "Generic media output must exclude platform shortcut formats")
    # The explicit shortcut export is a distinct caller with a restricted set of formats.
    tree = ast.parse(source(root, "YoutubeDL.py"))
    export = next(
        n
        for n in ast.walk(tree)
        if isinstance(n, ast.FunctionDef) and n.name == "_write_link_file"
    )
    planned = []
    templates = dict.fromkeys(("url", "desktop", "webloc"), "")
    env = dict(
        info_dict={"webpage_url": "fixture", "ext": "mp4"},
        iri_to_uri=str,
        try_get=lambda v, f: f(v),
        LINK_TEMPLATES=templates,
        replace_extension=functools.partial(helpers["_change_extension"], False),
        self=NS(
            prepare_filename=lambda *_: "album.mp4",
            _ensure_dir_exists=lambda name: planned.append(name) or False,
        ),
    )
    exec(compile(ast.Module(body=[export], type_ignores=[]), "export", "exec"), env)
    for ext in templates:
        env["_write_link_file"](ext)
    require(
        planned == ["album." + ext for ext in templates],
        "Explicit shortcut exports must retain their names",
    )


def image_viewer(root):
    calls = []

    def opened(path):
        calls.append(("open", path))

    def shell(cmd):
        calls.append(("shell", None))

    os_stub = NS(path=NS(exists=lambda p: True), startfile=opened, system=shell)
    env = definitions(
        find(root, "ImageShow.py"),
        {"Viewer", "WindowsViewer"},
        dict(
            os=os_stub,
            sys=NS(platform="win32", executable="python"),
            subprocess=NS(
                CREATE_NO_WINDOW=0,
                Popen=lambda a, **kw: calls.append(
                    ("cleanup", a[-1]) if isinstance(a, list) else ("shell", None)
                ),
            ),
            shutil=NS(),
        ),
    )
    filename = "Summer photos/April image.png"
    require(
        env["WindowsViewer"]().show_file(filename) == 1,
        "Viewer lost its success result",
    )
    require(
        calls == [("open", filename), ("cleanup", filename)],
        "Show and cleanup must receive the original path separately",
    )


def jvm_options(root):
    launch = Mock(return_value=object())
    subproc = NS(PIPE=-1, STDOUT=-2, DEVNULL=-3, Popen=launch)
    env = dict(
        re=re, os=os, subprocess=subproc, _java_bin="fixture-java", _java_options=[]
    )
    path = find(root, "internals.py")
    constants = {
        n.targets[0].id
        for n in ast.parse(path.read_text()).body
        if isinstance(n, ast.Assign)
        and isinstance(n.targets[0], ast.Name)
        and n.targets[0].id.startswith(("_SAFE_", "_MODULE_", "_UNSAFE_"))
    }
    java = definitions(
        path, constants | {"java", "_validate_java_options"}, env, assignments=True
    )["java"]
    java(["Demo"], classpath="classes", options=["-Xmx32m"], blocking=False)
    require(
        launch.call_args.args[0]
        == ["fixture-java", "-Xmx32m", "-cp", "classes", "Demo"],
        "Valid per-call memory option must be preserved",
    )
    try:
        java(
            ["Demo"],
            classpath="classes",
            options=["-fixture-unknown-option"],
            blocking=False,
        )
    except ValueError:
        pass
    require(
        launch.call_count == 1,
        "Unsupported per-call options must stop before process creation",
    )
