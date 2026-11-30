import weakref

from component import find


class Handle:
    def __init__(self, payload):
        self.payload = payload


class MemoryFFI:
    def def_extern(self):
        return lambda fn: fn

    new_handle = staticmethod(Handle)

    @staticmethod
    def from_handle(handle):
        return handle.payload


class Resolver:
    ARES_SUCCESS = 0

    def __init__(self):
        self.pending = []

    def ares_gethostbyname(self, channel, name, family, callback, handle):
        self.pending.append((name, family, callback, weakref.ref(handle)))

    def finish(self, result, status=0):
        _, _, callback, pending = self.pending.pop(0)
        handle = pending()
        if handle is None:
            raise RuntimeError("pending callback handle is no longer owned")
        callback(handle, status, 0, result)


def load(root, platform):
    path = find(root, "__init__.py")
    resolver = Resolver()
    env = dict(
        _ffi=MemoryFFI(),
        _lib=resolver,
        parse_name=lambda s: s.encode("ascii"),
        ares_host_result=lambda value: value,
    )
    exec(compile(path.read_text(), str(path), "exec"), env)
    resolver._host_cb = env["_host_cb"]

    def channel():
        obj = env["Channel"]()
        obj._channel = [object()]
        return obj

    return dict(channel=channel, resolver=resolver)
