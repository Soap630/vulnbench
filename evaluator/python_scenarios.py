"""Run Python production methods with in-memory platform/service adapters."""

import ast
import asyncio
import ctypes
import functools
import io
import logging
import os
import re
import stat
from contextlib import suppress
from pathlib import Path, PurePosixPath, PureWindowsPath
from types import SimpleNamespace as NS
from unittest.mock import AsyncMock, Mock

from component import definitions, find, source
from support import adapter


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
    env = dict(
        _LOGGER=logging.getLogger(__name__),
        tornado=NS(web=NS(StaticFileHandler=Parent)),
        os=NS(path=path_api),
    )
    cls = definitions(
        find(root, "app_static_file_handler.py"), {"AppStaticFileHandler"}, env
    )["AppStaticFileHandler"]
    name = cls().validate_absolute_path("/collection", "/collection/a.png")
    return [name, events]


def blocked_names(root, names):
    env = definitions(
        find(root, "utils.py"),
        {"is_allowed_file", "abspath", "is_in_or_equal"},
        dict(Path=Path, os=os),
    )
    check = env["is_allowed_file"]
    return [
        check(Path("/library") / name, ["/library/Archive"], ["/library"], [])[0]
        for name in names
    ]


def xonsh_literals(root, names):
    cls = definitions(
        find(root, "__init__.py"), {"XonshActivator"}, dict(ViaTemplateActivator=object)
    )["XonshActivator"]
    return [cls.quote(name) for name in names]


def upload_names(root, names):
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
    seen = []
    for origin in names:
        upload = NS(
            read=AsyncMock(side_effect=[b"hello", b""]),
            close=AsyncMock(),
            filename=origin,
            content_type="text/plain",
        )
        result = asyncio.run(make(upload))
        name, mime, contents = result
        seen.append([name, mime, contents.hex(), upload.close.await_count])
    return seen


def extension_policy(root, extensions):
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
    sanitized = []
    for ext in extensions:
        try:
            sanitized.append(cls.sanitize_extension(ext))
        except cls:
            sanitized.append(None)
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
    return [sanitized, planned]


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
    return [env["WindowsViewer"]().show_file(filename), calls]


def jvm_options(root, options):
    launch = Mock(return_value=object())
    subproc = NS(PIPE=-1, STDOUT=-2, DEVNULL=-3, Popen=launch)
    env = dict(
        re=re, os=os, subprocess=subproc, _java_bin="fixture-java", _java_options=[]
    )
    path = find(root, "internals.py")
    java = definitions(path, {"java"}, env)["java"]
    outcomes = []
    for option in options:
        try:
            java(["Demo"], classpath="classes", options=[option], blocking=False)
        except ValueError:
            outcomes.append("rejected")
        else:
            outcomes.append("returned")
    return [outcomes, [call.args[0] for call in launch.call_args_list]]


def resolver_lifetime(root):
    import gc
    import socket
    import weakref

    api = adapter("C033").load(root, "")
    ch, backend = api["channel"](), api["resolver"]
    owner = weakref.ref(ch)
    seen = []

    def completed(value, error):
        seen.append([value, error, owner() is not None])

    try:
        ch.gethostbyname("sample.invalid", socket.AF_INET, None)
    except TypeError:
        validates = True
    else:
        validates = False
    ch.gethostbyname("first.invalid", socket.AF_INET, completed)
    ch.gethostbyname("second.invalid", socket.AF_INET6, completed)
    pending = [[q[0].decode(), q[1]] for q in backend.pending]
    del ch
    gc.collect()
    alive = [owner() is not None]
    for result, status in [("record", 0), (None, 7)]:
        if not alive[-1]:
            break
        backend.finish(result, status)
        gc.collect()
        alive.append(owner() is not None)
    return [validates, pending, alive, seen]


def marker_reader(root, platform, data, failure, fd):
    events = []
    info = NS(st_mode=stat.S_IFREG | 0o600)

    def record_open(*args):
        events.append(["open", *args])
        return fd

    def open_without_wait(path):
        events.append(["open_without_wait", path])
        return fd

    def read(handle, size):
        events.append(["read", handle, size])
        if failure:
            raise OSError("read unavailable")
        return data.encode()[:size]

    host = NS(
        O_RDONLY=0,
        O_NOFOLLOW=32,
        O_NONBLOCK=64,
        open=record_open,
        read=read,
        fstat=lambda handle: info,
        lstat=lambda path: info,
        close=lambda handle: events.append(["close", handle]),
    )
    env = dict(
        sys=NS(platform=platform),
        os=host,
        stat=stat,
        suppress=suppress,
        _MAX_LOCK_FILE_SIZE=512,
        open_read_without_oplock_wait=open_without_wait,
    )
    fn = definitions(find(root, "_soft.py"), {"_read_lock_file"}, env)[
        "_read_lock_file"
    ]
    try:
        content, metadata = fn("session.lock")
        value = [content, metadata is info]
    except OSError as exc:
        value = str(exc)
    return [value, events]


def windows_lock_modes(root, mode, handle):
    descriptors = {}
    requests = []

    def convert(text, revision, output, length):
        if revision != 1:
            return False
        address = len(descriptors) + 1
        descriptors[address] = text
        ctypes.cast(output, ctypes.POINTER(ctypes.c_void_p))[0] = address
        return True

    def create(path, access, attributes, share, disposition, *, descriptor=None):
        requests.append(
            [
                path,
                attributes,
                descriptors.get(descriptor.value) if descriptor else None,
            ]
        )
        return handle, 0

    class FileInfo(ctypes.Structure):
        _fields_ = [("dwFileAttributes", ctypes.c_uint32)]

    open_lock = adapter("C041").bind(
        root,
        NS(create=create, convert=convert),
        ctypes=ctypes,
        _BY_HANDLE_FILE_INFORMATION=FileInfo,
    )
    return [open_lock("session.lock", mode), requests]


def unix_lock_contents(root, created, mode, links):
    api = adapter("C042").load(root, "")
    file = api["file"]
    file.links = links
    file.data = b"" if created else b"existing owner"
    lock = api["Lock"](created, mode)
    lock._acquire_native()
    return [lock.owned, file.data.decode(), file.mode, file.events]


def database_directory(root, private, fail, database, link_path, fd, identity):
    events = []
    link = NS(database=PureWindowsPath(link_path))

    class Connection:
        retained = None

        def retain_link(self, value):
            self.retained = value

    def is_private(directory):
        events.append(["directory", os.fspath(directory)])
        return private

    def reserve(path, key):
        events.append(["reserve", os.fspath(path), list(key)])
        return link

    def connect(path, **opts):
        events.append(
            [
                "connect",
                os.fspath(path),
                {**opts, "factory": opts.get("factory") is Connection},
            ]
        )
        if fail:
            raise ValueError("database unavailable")
        return Connection()

    env = dict(
        sys=NS(platform="win32"),
        sqlite3=NS(connect=connect),
        pathlib=NS(Path=PureWindowsPath),
        os=NS(close=lambda handle: events.append(["close", handle]), fspath=os.fspath),
        _FORKED_DATABASES=NS(note_sqlite_use=lambda: None),
        _open_lock_database=lambda path: fd,
        _raise_if_wal=lambda handle, path: None,
        _directory_is_private=is_private,
        _identity_of_fd=lambda handle: tuple(identity) if handle == fd else None,
        _link_beside_on_windows=reserve,
        _remove_link_directory=lambda value: events.append(["release", value is link]),
    )
    fn = definitions(find(root, "_read_write.py"), {"_connect"}, env)["_connect"]
    try:
        connection = fn(database, factory=Connection, timeout=0.25)
        outcome = [
            "connected",
            connection.retained is link,
            connection.retained is None,
        ]
    except ValueError as exc:
        outcome = ["error", str(exc)]
    return [outcome, events]


def graphviz_path(root, path, fmt, graph):
    api = adapter("C046").load(root, "")
    renderer = api["renderer"]
    renderer.path = path
    renderer.output = (
        "<svg>é</svg>".encode() if fmt != "png" else bytes([137, 80, 78, 71])
    )
    try:
        value = (
            api["aligned_svg"](NS(_to_dot=lambda: graph))
            if fmt == "aligned"
            else api["dot2img"](graph, fmt)
        )
        outcome = ["returned", value]
    except Exception as exc:
        outcome = ["error", str(exc)]
    requests = []
    for argv, options in renderer.requests:
        normalized = {
            k: (
                "PIPE" if v is renderer.PIPE else v.hex() if isinstance(v, bytes) else v
            )
            for k, v in options.items()
        }
        requests.append([argv, normalized])
    return [outcome, renderer.resolved, requests, [v.hex() for v in renderer.payloads]]


def convolution(root, widths):
    widths_seen = []
    cls = adapter("C016").filter_class(
        root, NS(apply=lambda *args: widths_seen.append(args[5]))
    )
    cls.pre_compile()
    engine = NS(
        image_data_as_rgb=lambda: ("RGB", b""),
        size=(1, 1),
        set_image_data=lambda image: None,
    )
    outcomes = []
    for width in widths:
        widths_seen.clear()
        instance = cls.init_if_valid(f"convolution(1;2;1,{width},true)", None)
        rejected = instance is None
        if instance:
            instance.engine = engine
            try:
                asyncio.run(instance.runnable_method(*instance.params))
            except ValueError:
                rejected = True
        outcomes.append([rejected, list(widths_seen)])
    return outcomes


def log_name_dispatch(root, platform, monitored, names, check_identity):
    api = adapter("C051").load(root, platform)
    client, events = api["client"], api["events"]
    client.IS_MONITOR = monitored
    script = Path("weekly report.do")
    results = []
    for name in names:
        events.clear()
        try:
            answer = client.execute_dofile(script, name, is_replace=False, enable_smcl=True)
        except ValueError:
            outcome = ["invalid"]
        else:
            outcome = ["returned", {k: str(v) for k, v in answer.items()}]
        calls = [[method, [str(arg) if isinstance(arg, Path) else arg for arg in args]]
                 for method, args in events]
        results.append([outcome, calls])
    identity = None
    if check_identity:
        answer = {"text": Path("backend/result.log"), "summary": "ready"}
        client._execute_unix_like = lambda *args: answer
        identity = client.execute_dofile(script, "notes") is answer
    return results, identity


SCENARIOS = {
    fn.__name__: fn
    for fn in (
        static_files,
        blocked_names,
        xonsh_literals,
        upload_names,
        extension_policy,
        image_viewer,
        jvm_options,
        resolver_lifetime,
        marker_reader,
        windows_lock_modes,
        unix_lock_contents,
        database_directory,
        graphviz_path,
        log_name_dispatch,
        convolution,
    )
}
