from pathlib import PurePosixPath
from textwrap import dedent
from types import SimpleNamespace


class Renderer:
    PIPE = object()

    def __init__(self):
        self.path = "/Applications/Graph Tools/bin/dot"
        self.requests = []
        self.resolved = []
        self.payloads = []
        self.output = b"<svg/>"

    def find_binary(self, name):
        self.resolved.append(name)
        if self.path is None:
            raise LookupError(name)
        return str(PurePosixPath(self.path))

    def run(self, args, **options):
        self.requests.append((args, options))
        captures_output = options.get("capture_output") or options.get("stdout") is self.PIPE
        output = self.output.decode() if options.get("text") else self.output
        return SimpleNamespace(stdout=output if captures_output else None)

    def Popen(self, args, **options):
        self.requests.append((args, options))
        return self

    def communicate(self, payload):
        self.payloads.append(payload)
        return self.output, b""


def load(root, platform):
    renderer = Renderer()
    bindings = {"subprocess": renderer, "find_binary": renderer.find_binary}
    for name in ("nltk/parse/dependencygraph.py", "nltk/translate/api.py"):
        path = root / name
        exec(compile(dedent(path.read_text()), str(path), "exec"), bindings)
    return {"renderer": renderer, "dot2img": bindings["dot2img"], "aligned_svg": bindings["_repr_svg_"]}
