from dataclasses import dataclass
from http import HTTPStatus
import posixpath
import re
from types import SimpleNamespace


def load(root, platform):
    source = root / "qt/aqt/mediasrv.py"
    catalog = {"media/notes.css", "addons/17/notes.css", "media/diagram.png"}
    path = SimpleNamespace(join=posixpath.join, isdir=lambda name: False, exists=catalog.__contains__)
    manager = SimpleNamespace(getWebExports=lambda addon: r".*\.css" if addon == "17" else None,
                              addonsFolder=lambda: "addons")
    def send_file(name, **kwargs):
        return SimpleNamespace(headers={}, status=200, age=kwargs["max_age"])
    namespace = dict(dataclass=dataclass, re=re, os=SimpleNamespace(path=path), dev_mode=False,
                     aqt=SimpleNamespace(mw=SimpleNamespace(addonManager=manager)),
                     flask=SimpleNamespace(send_file=send_file), ensure_safe_path=posixpath.join,
                     _mime_for_path=lambda name: "text/plain", HTTPStatus=HTTPStatus,
                     _text_response=lambda code, text: SimpleNamespace(headers={}, status=int(code), age=None),
                     Response=object, NotFound=SimpleNamespace)
    exec(compile(source.read_text(), source, "exec"), namespace)
    def media(name):
        request = namespace["_extract_addon_request"](name)
        if request is None:
            request = namespace["LocalFileRequest"]("media", name)
        if not isinstance(request, namespace["LocalFileRequest"]):
            return 404, None, {}
        response = namespace["_handle_local_file_request"](request)
        return response.status, response.age, response.headers
    return {"media": media}
