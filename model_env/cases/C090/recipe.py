import ntpath
import posixpath
import textwrap
from types import SimpleNamespace

def load(root, platform):
    code = compile(textwrap.dedent((root / "mako/template.py").read_text()), "template.py", "exec")
    def normalize(name):
        host = ntpath if platform == "windows" else posixpath
        ns = {"self": SimpleNamespace(uri=name), "os": SimpleNamespace(path=host), "posixpath": posixpath}
        exec(code, ns)
        return ns["u_norm"]
    return {"normalize": normalize}
