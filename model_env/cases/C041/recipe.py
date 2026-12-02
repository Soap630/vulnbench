import ctypes
from functools import cache
from textwrap import dedent
from types import SimpleNamespace


class FileInfo(ctypes.Structure):
    _fields_ = [("dwFileAttributes", ctypes.c_uint32)]


class Native:
    def __init__(self, handle=37):
        self.handle = handle
        self.requests = []
        self.descriptors = {}

    def create(self, path, access, attributes, share, disposition, *, descriptor=None):
        text = self.descriptors.get(descriptor.value) if descriptor else None
        self.requests.append((path, attributes, text))
        return self.handle, 0

    def convert(self, text, revision, output, length):
        if revision != 1:
            return False
        address = len(self.descriptors) + 1
        self.descriptors[address] = text
        ctypes.cast(output, ctypes.POINTER(ctypes.c_void_p))[0] = address
        return True


def bind(root, native, **bindings):
    api = {
        "cache": cache, "os": SimpleNamespace(O_RDWR=2, O_CREAT=256, O_NOINHERIT=128),
        "sys": SimpleNamespace(audit=lambda *args: None),
        "_nt_create": native.create, "_advapi32": SimpleNamespace(
            ConvertStringSecurityDescriptorToSecurityDescriptorW=native.convert),
        "ctypes": ctypes,
        "_kernel32": SimpleNamespace(GetFileInformationByHandle=lambda fd, info: True),
        "_BY_HANDLE_FILE_INFORMATION": FileInfo,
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
