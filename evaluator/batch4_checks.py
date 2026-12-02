"""Check ordinary cache and file-management operations against in-memory services."""

import re
from pathlib import Path, PureWindowsPath

from native_checks import cpp
from observations import observe
from support import asset, adapter, require, run_process


def directory_cache(root):
    run_process(["node", str(asset("directory_cache.cjs")), str(root)], root)


def marker_reader(root):
    for platform, expected, fd in (("win32", "open_without_wait", 31), ("linux", "open", 52)):
        for data, result in [("123\nstation\n", "123\nstation\n"), ("", ""), ("a" * 513, None)]:
            value, events = observe(root, "marker_reader", platform, data, False, fd)
            require(value == [result, True], "Preserve bounded contents and metadata")
            require([e[0] for e in events] == [expected, "read", "close"]
                    and events[0][1] == "session.lock" and events[1:] == [["read", fd, 513], ["close", fd]],
                    "Choose the platform reader and close its descriptor")
        value, events = observe(root, "marker_reader", platform, "", True, fd)
        require(value == "read unavailable" and events[-1:] == [["close", fd]], "Close after a read error")


def windows_lock_modes(root):
    for mode in (0o400, 0o600, 0o700, 0o640, 0o644, 0o444, 0o660):
        fd, requests = observe(root, "windows_lock_modes", mode, 83)
        require(fd == 83 and len(requests) == 1, "Return the opened descriptor")
        path, attrs, descriptor = requests[0]
        require(path == "session.lock" and attrs == (128 if mode & 0o200 else 1),
                "Preserve the path and owner-write attribute")
        if mode & 0o077:
            require(descriptor is None, "Shared modes use inherited permissions")
        else:
            require(isinstance(descriptor, str) and descriptor.startswith("D:"),
                    "Request a protected descriptor for a private file")
            entries = re.findall(r"\(([^()]*)\)", descriptor)
            prefix = descriptor.partition("(")[0]
            require(prefix in {"D:P", "D:PAI", "D:AIP"} and
                    descriptor == prefix + "".join(f"({entry})" for entry in entries), "Protected DACL")
            trustees = []
            for entry in entries:
                fields = entry.split(";")
                require(len(fields) == 6 and fields[:2] == ["A", ""] and fields[3:5] == ["", ""]
                        and fields[2].lower() in {"fa", "ga", "0x1f01ff"}, "Full file control")
                trustees.append(fields[5])
            require(sorted(trustees) == ["BA", "OW", "SY"], "Only the owner, administrators and system")


def unix_lock_contents(root):
    for created, mode in ((False, 0o600), (True, 0o600), (False, None), (True, None)):
        owned, contents, final_mode, events = observe(root, "unix_lock_contents", created, mode, 1)
        require(owned == [17, [3, 4]], "Record ownership of the opened file")
        require(contents == ("" if created else "existing owner") and all(e[0] != "truncate" for e in events),
                "Preserve the lock file contents")
        require(final_mode == (mode if created and mode is not None else 0o644),
                "Only set an explicit mode on creation")
    owned, _, _, events = observe(root, "unix_lock_contents", False, 0o600, 0)
    require(owned is None and ["close", 17] in events, "Release an unnamed descriptor")


def database_directory(root):
    database = str(PureWindowsPath("books/records.db"))
    for private in (False, True):
        for fail in (False, True):
            link_path = str(PureWindowsPath("shared/session/linked.db"))
            fd, identity = 41, [9, 123]
            outcome, events = observe(root, "database_directory", private, fail, database, link_path, fd, identity)
            expected = [["directory", "books"]]
            if not private:
                expected.append(["reserve", database, identity])
            expected.append(["connect", database if private else link_path,
                             dict(check_same_thread=False, factory=True, cached_statements=0, timeout=0.25)])
            if fail and not private:
                expected.append(["release", True])
            expected.append(["close", fd])
            require(events == expected, "Select the database and balance resource ownership")
            require(outcome == (["error", "database unavailable"] if fail else ["connected", not private, private]),
                    "Propagate connection errors and retain the link on success")


def frame_identity(root):
    component = adapter("C044").generate(root, "")["component.hpp"]
    cpp(component + r"""
#include <cassert>
void check_fixture() {
    content::WebContents web{};
    WebContentsPermissionHelper helper{&web};
    url::Origin site{{"https://docs.invalid/"}};
    url::Origin supplement{{"https://notes.invalid/"}};
    content::RenderFrameHost main{&web, site}, appendix{&web, supplement}, notes{&web, site};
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
        assert(request.origin.spec() == frame->GetLastCommittedOrigin().GetURL().spec() && "CONTRACT: supply the frame origin");
        assert(request.permission == blink::PermissionType::SERIAL && "CONTRACT: serial metadata");
        assert(request.details.values.contains("securityOrigin") &&
               request.details.values.at("securityOrigin") == frame->GetLastCommittedOrigin().GetURL().spec() && "CONTRACT: consistent details");
    }
}
""")
