import os
import re
import textwrap
from types import SimpleNamespace

def load(root, platform):
    prefix = root / "mako"
    units = [compile(textwrap.dedent((prefix / f).read_text()), f, "exec") for f in ("lookup.py", "template.py")]
    def names(uri):
        ns = {"re": re, "uri": uri, "self": SimpleNamespace(uri=uri), "os": os}
        for unit in units:
            exec(unit, ns)
        return ns["u"], ns["u_norm"]
    return {"names": names}
