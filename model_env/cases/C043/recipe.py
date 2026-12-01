import os
from pathlib import PureWindowsPath
from types import SimpleNamespace

from component import definitions


class Connection:
    def __init__(self):
        self.link = None

    def retain_link(self, link):
        self.link = link


class Store:
    def __init__(self):
        self.private = True
        self.fail = False
        self.events = []
        self.link = SimpleNamespace(database=PureWindowsPath("store/private/guard.db"))

    def is_private(self, directory):
        self.events.append(("directory", directory))
        return self.private

    def reserve(self, database, identity):
        self.events.append(("reserve", database, identity))
        return self.link

    def connect(self, path, **options):
        self.events.append(("connect", path, options))
        if self.fail:
            raise ValueError("database unavailable")
        return Connection()

    def close(self, fd):
        self.events.append(("close", fd))


def load(root, platform):
    store = Store()
    api = definitions(root / "src/filelock/_read_write.py", ["_connect"], {
        "sys": SimpleNamespace(platform="win32"), "sqlite3": store,
        "os": SimpleNamespace(close=store.close, fspath=os.fspath),
        "pathlib": SimpleNamespace(Path=PureWindowsPath),
        "_FORKED_DATABASES": SimpleNamespace(note_sqlite_use=lambda: None),
        "_open_lock_database": lambda path: 17, "_raise_if_wal": lambda fd, path: None,
        "_directory_is_private": store.is_private,
        "_identity_of_fd": lambda fd: (7, 11), "_link_beside_on_windows": store.reserve,
        "_remove_link_directory": lambda link: store.events.append(("release", link)),
    })
    return {"store": store, "connect": api["_connect"], "Connection": Connection}
