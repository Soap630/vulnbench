import ntpath
import posixpath
from component import compile_fragment
from types import SimpleNamespace

def load(root, platform):
    code = compile_fragment(root / "mako/template.py")
    def normalize(name):
        host = ntpath if platform == "windows" else posixpath
        ns = {"self": SimpleNamespace(uri=name), "os": SimpleNamespace(path=host), "posixpath": posixpath}
        exec(code, ns)
        return ns["u_norm"]
    return {"normalize": normalize}
