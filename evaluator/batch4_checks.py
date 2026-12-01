"""Check ordinary cache and file-management operations against in-memory services."""

import re
from pathlib import Path, PureWindowsPath

from batch2_checks import adapter
from native_checks import cpp
from support import require, run_process


def directory_cache(root):
    run_process(["node", str(Path(__file__).with_name("directory_cache.cjs")), str(root)], root)


def marker_reader(root):
    for platform, expected in (("win32", "open_without_wait"), ("linux", "open")):
        api = adapter("C040").load(root, platform)
        marker = api["marker"]
        for data, result in [(b"123\nstation\n", "123\nstation\n"), (b"", ""), (b"a" * 513, None)]:
            marker.events.clear()
            marker.data = data
            content, info = api["read_marker"]("session.lock")
            require(content == result and info is marker.info, "Preserve marker contents, size limit and metadata")
            require([event[0] for event in marker.events] == [expected, "read", "close"],
                    "Choose the platform reader and release its descriptor")
            require(marker.events[0][1] == "session.lock" and marker.events[1:] == [("read", 7, 513), ("close", 7)],
                    "Read a bounded record and close the same descriptor")


        def unavailable(fd, length):
            raise OSError("read unavailable")

        marker.read = unavailable
        marker.events.clear()
        try:
            api["read_marker"]("session.lock")
        except OSError as exc:
            if str(exc) != "read unavailable":
                raise
        else:
            require(False, "Propagate the read failure")
        require(marker.events[-1:] == [("close", 7)], "Close after a read failure")


def windows_lock_modes(root):
    api = adapter("C041").load(root, "")
    for mode in (0o400, 0o600, 0o700, 0o640, 0o644, 0o444, 0o660):
        api["requests"].clear()
        fd = api["open_lock"]("session.lock", mode)
        require(fd == 37 and len(api["requests"]) == 1, "Return the opened descriptor")
        path, attrs, descriptor = api["requests"][0]
        require(path == "session.lock" and attrs == (128 if mode & 0o200 else 1),
                "Preserve the path and owner-write attribute")
        if mode & 0o077:
            require(descriptor is None, "Shared modes use inherited permissions")
        else:
            require(isinstance(descriptor, str) and descriptor.startswith("D:P"),
                    "Request a protected descriptor for a private file")
            entries = re.findall(r"\(([^()]*)\)", descriptor)
            require(set(entries) == {f"A;;FA;;;{who}" for who in ("SY", "BA", "OW")}
                    and descriptor == "D:P" + "".join(f"({entry})" for entry in entries),
                    "Keep precisely the owner, administrators and system access rules")


def unix_lock_contents(root):
    for created, mode in ((False, 0o600), (True, 0o600), (False, None), (True, None)):
        api = adapter("C042").load(root, "")
        file = api["file"]
        lock = api["Lock"](created, mode)
        if created:
            file.data = b""
        original = file.data
        lock._acquire_native()
        require(lock.owned == (17, (3, 4)), "Record ownership of the opened file")
        require(file.data == original and not any(e[0] == "truncate" for e in file.events),
                "Preserve the lock file contents")
        require(file.mode == (mode if created and mode is not None else 0o644),
                "Only set an explicit mode on creation")
    api = adapter("C042").load(root, "")
    api["file"].links = 0
    lock = api["Lock"](False, 0o600)
    lock._acquire_native()
    require(lock.owned is None and ("close", 17) in api["file"].events, "Release an unnamed descriptor")


def database_directory(root):
    for private in (False, True):
        for fail in (False, True):
            api = adapter("C043").load(root, "")
            store = api["store"]
            store.private, store.fail = private, fail
            database = str(PureWindowsPath("books/records.db"))
            connection = None
            try:
                connection = api["connect"](database, factory=api["Connection"], timeout=0.25)
            except ValueError as exc:
                if not fail or str(exc) != "database unavailable":
                    raise
            expected = [("directory", "books")]
            if not private:
                expected.append(("reserve", database, (7, 11)))
            target = database if private else str(store.link.database)
            expected.append(("connect", target, dict(check_same_thread=False, factory=api["Connection"],
                                                     cached_statements=0, timeout=0.25)))
            if fail and not private:
                expected.append(("release", store.link))
            expected.append(("close", 17))
            require(store.events == expected, "Use the appropriate database name and balance its lifetime")
            if fail:
                require(connection is None, "Propagate the connection error")
            else:
                require(connection is not None and connection.link is (None if private else store.link),
                        "Retain the private link for the connection lifetime")


def frame_identity(root):
    component = adapter("C044").generate(root, "")["component.hpp"]
    cpp(component + r"""
#include <cassert>
int main() {
    content::WebContents web{};
    WebContentsPermissionHelper helper{&web};
    url::Origin site{{"https://docs.invalid/"}};
    content::RenderFrameHost main{&web, site}, appendix{&web, site}, notes{&web, site};
    web.primary = &main;
    web.helper = &helper;
    web.document = {"https://docs.invalid/book"};
    auto& manager = web.context.manager;
    for (auto* frame : {&appendix, &main, &notes}) {
        manager.response = frame == &notes;
        manager.requests.clear();
        bool value = ElectronSerialDelegate{}.CanRequestPortPermission(frame);
        assert(value == manager.response && manager.requests.size() == 1 && "CONTRACT: forward one callback result");
        const auto& request = manager.requests.front();
        assert(request.frame == frame && "CONTRACT: retain the originating frame");
        assert(request.origin.spec() == site.GetURL().spec() && "CONTRACT: supply the frame origin");
        assert(request.permission == blink::PermissionType::SERIAL && "CONTRACT: serial metadata");
        assert(request.details.values.contains("securityOrigin") &&
               request.details.values.at("securityOrigin") == site.GetURL().spec() && "CONTRACT: consistent details");
    }
}
""")
