from component import definitions, find

from types import SimpleNamespace as NS
import logging
import os


def load(root, platform):
    events = []

    class Handler:
        def validate_absolute_path(self, root, path):
            events.append(("validate", path))
            return path

    def isdir(path):
        events.append(("isdir", path))
        return False

    paths = NS(
        realpath=lambda p: p,
        isdir=isdir,
        exists=lambda p: False,
        commonpath=os.path.commonpath,
    )
    ns = definitions(
        find(root, "app_static_file_handler.py"),
        {"AppStaticFileHandler"},
        dict(
            _LOGGER=logging.getLogger(__name__),
            tornado=NS(web=NS(StaticFileHandler=Handler, HTTPError=ValueError)),
            os=NS(path=paths),
        ),
    )
    return dict(handler=ns["AppStaticFileHandler"](), events=events)
