from component import definitions, find

import ast, os, re
from types import SimpleNamespace as NS


def load(root, platform):
    events = []

    def launch(cmd, **kwargs):
        events.append(list(cmd))
        return NS(returncode=0, communicate=lambda: (b"", b""))

    path = find(root, "internals.py")
    constants = {
        t.id
        for n in ast.parse(path.read_text()).body
        if isinstance(n, ast.Assign)
        for t in n.targets
        if isinstance(t, ast.Name) and t.id.isupper()
    }
    needed = {k for k in constants if k.startswith(("_SAFE_", "_UNSAFE_", "_MODULE_"))}
    ns = definitions(
        path,
        needed | {"java", "_validate_java_options"},
        dict(
            re=re,
            os=os,
            _java_bin="java",
            _java_options=[],
            subprocess=NS(PIPE=-1, STDOUT=-2, DEVNULL=-3, Popen=launch),
        ),
        assignments=True,
    )
    return dict(java=ns["java"], events=events)
