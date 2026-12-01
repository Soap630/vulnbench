from functools import cache
from textwrap import dedent
from types import SimpleNamespace


class Native:
    def __init__(self):
        self.requests = []

    def create(self, path, access, attributes, share, disposition, *, descriptor=None):
        self.requests.append((path, attributes, descriptor.value if descriptor else None))
        return 37, 0

    @staticmethod
    def convert(text, revision, output, length):
        output.value = text
        return revision == 1


def bind(root, native, **bindings):
    api = {
        "cache": cache, "os": SimpleNamespace(O_RDWR=2, O_CREAT=256, O_NOINHERIT=128),
        "sys": SimpleNamespace(audit=lambda *args: None),
        "_nt_create": native.create, "_advapi32": SimpleNamespace(
            ConvertStringSecurityDescriptorToSecurityDescriptorW=native.convert),
        "ctypes": SimpleNamespace(c_void_p=SimpleNamespace, byref=lambda obj: obj),
        "_kernel32": SimpleNamespace(GetFileInformationByHandle=lambda fd, info: True),
        "_BY_HANDLE_FILE_INFORMATION": lambda: SimpleNamespace(dwFileAttributes=0),
        "msvcrt": SimpleNamespace(open_osfhandle=lambda handle, flags: handle),
        "_ACCESS_DENIED_PROBES": 2, "_STATUS_SUCCESS": 0, "_STATUS_ACCESS_DENIED": 1,
        "_FILE_ATTRIBUTE_NORMAL": 128, "_FILE_ATTRIBUTE_READONLY": 1,
        "_FILE_ATTRIBUTE_REPARSE_POINT": 1024, "_DESIRED_ACCESS": 0xc0100000,
        "_FILE_SHARE_READ_WRITE": 3, "_FILE_OPEN_IF": 3,
    }
    api.update(bindings)
    path = root / "src/filelock/_windows.py"
    exec(compile("from __future__ import annotations\n" + dedent(path.read_text()), str(path), "exec"), api)
    return api["_open_non_reparse_fd"]


def load(root, platform):
    native = Native()
    return {"open_lock": bind(root, native), "requests": native.requests}
