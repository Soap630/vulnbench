import stat
from contextlib import suppress
from types import SimpleNamespace

from component import definitions


class Marker:
    O_RDONLY, O_NOFOLLOW, O_NONBLOCK = 0, 1, 2

    def __init__(self):
        self.data = b"125\nworkstation\n"
        self.info = SimpleNamespace(st_mode=stat.S_IFREG | 0o600)
        self.events = []

    def lstat(self, path):
        return self.info

    def fstat(self, fd):
        return self.info

    def open(self, path, flags):
        self.events.append(("open", path, flags))
        return 7

    def open_without_wait(self, path):
        self.events.append(("open_without_wait", path))
        return 7

    def read(self, fd, length):
        self.events.append(("read", fd, length))
        return self.data[:length]

    def close(self, fd):
        self.events.append(("close", fd))


def load(root, platform):
    marker = Marker()
    api = definitions(root / "src/filelock/_soft.py", ["_read_lock_file"], {
        "sys": SimpleNamespace(platform=platform), "os": marker, "stat": stat,
        "suppress": suppress, "_MAX_LOCK_FILE_SIZE": 512,
        "open_read_without_oplock_wait": marker.open_without_wait,
    })
    return {"marker": marker, "read_marker": api["_read_lock_file"]}
