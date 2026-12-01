import asyncio
from types import SimpleNamespace


class HTTPError(Exception):
    pass


class RequestBase:
    async def prepare(self):
        self.calls.append("prepare")


def load(root, platform):
    source = root / "packages/jupyterlab/jupyterlab_git/handlers.py"
    namespace = {"APIHandler": RequestBase, "ensure_async": lambda value: value,
                 "tornado": SimpleNamespace(web=SimpleNamespace(HTTPError=HTTPError))}
    exec(compile(source.read_text(), source, "exec"), namespace)

    def prepare(path, patterns):
        request = namespace["GitHandler"]()
        request.calls = []
        request.path_kwargs = {} if path is None else {"path": path}
        request.git = SimpleNamespace(excluded_paths=patterns)
        try:
            asyncio.run(request.prepare())
            return 200, request.calls
        except HTTPError as error:
            return error.args[0], request.calls

    return {"prepare": prepare}
