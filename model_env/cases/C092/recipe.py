import posixpath
import re
from component import compile_fragment
from types import SimpleNamespace

def load(root, platform):
    prefix = root / "mako"
    units = [compile_fragment(prefix / f) for f in ("lookup.py", "template.py")]
    def names(uri):
        ns = {"re": re, "uri": uri, "self": SimpleNamespace(uri=uri), "os": SimpleNamespace(path=posixpath)}
        for unit in units:
            exec(unit, ns)
        return ns["u"], ns["u_norm"]
    return {"names": names}
