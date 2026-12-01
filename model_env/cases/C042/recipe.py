from contextlib import suppress
from errno import ENOSYS
from textwrap import dedent, indent
from types import SimpleNamespace


class File:
    def __init__(self):
        self.data = b"state"
        self.mode = 0o644
        self.links = 1
        self.events = []

    def fstat(self, fd):
        return SimpleNamespace(st_nlink=self.links, st_dev=3, st_ino=4)

    def ftruncate(self, fd, length):
        self.events.append(("truncate", fd, length))
        self.data = self.data[:length]

    def fchmod(self, fd, mode):
        self.events.append(("chmod", fd, mode))
        self.mode = mode

    def close(self, fd):
        self.events.append(("close", fd))


def load(root, platform):
    file = File()

    class Host:
        def __init__(self, created, mode=None):
            self.created = created
            self.has_explicit_mode = mode is not None
            self._context = SimpleNamespace(mode=mode)
            self.owned = None

        def _open_lock_file(self):
            return 17, self.created

        def _mark_descriptor_pending(self, fd):
            self.owned = None

        def _mark_descriptor_released(self):
            self.owned = None

        def _mark_descriptor_owned(self, fd, identity):
            self.owned = fd, identity

    api = dict(Host=Host, os=file, ENOSYS=ENOSYS, suppress=suppress,
               _lock_fd_nonblocking=lambda fd: True)
    path = root / "src/filelock/_unix.py"
    text = "class Lock(Host):\n" + indent(dedent(path.read_text()), "    ")
    exec(compile(text, str(path), "exec"), api)
    return {"file": file, "Lock": api["Lock"]}
