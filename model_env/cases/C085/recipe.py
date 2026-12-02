import posixpath
from types import SimpleNamespace


def load(root, platform):
    source = root / "starlette/staticfiles.py"
    calls = []

    def record(operation, path):
        calls.append((operation, path))
        return posixpath.normpath(path)

    def stat(path):
        calls.append(("stat", path))
        if path == "/public/Notes.txt":
            return "metadata"
        raise FileNotFoundError(path)

    paths = SimpleNamespace(join=posixpath.join, commonpath=posixpath.commonpath,
                            isabs=posixpath.isabs, normpath=posixpath.normpath, sep=posixpath.sep,
                            abspath=lambda p: record("absolute", p),
                            realpath=lambda p: record("real", p))
    namespace = {"os": SimpleNamespace(path=paths, sep=posixpath.sep, stat=stat, stat_result=object)}
    exec(compile(source.read_text(), source, "exec"), namespace)

    def lookup(name, follow=False):
        instance = namespace["StaticFiles"]()
        instance.all_directories = ["/first", "/public"]
        instance.follow_symlink = follow
        calls.clear()
        result = instance.lookup_path(name)
        return result, list(calls)

    return {"lookup": lookup}
