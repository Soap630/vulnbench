from component import definitions, find

import os, re
from types import SimpleNamespace as NS


def load(root, platform):
    events = []

    def launch(cmd, **kwargs):
        events.append(list(cmd))
        return NS(returncode=0, communicate=lambda: (b"", b""))

    path = find(root, "internals.py")
    ns = definitions(
        path,
        {"java"},
        dict(
            re=re,
            os=os,
            _java_bin="java",
            _java_options=[],
            subprocess=NS(PIPE=-1, STDOUT=-2, DEVNULL=-3, Popen=launch),
        ),
    )
    return dict(java=ns["java"], events=events)
