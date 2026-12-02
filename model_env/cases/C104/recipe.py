import io
import os.path
import textwrap
import urllib.parse
from types import SimpleNamespace

def load(root, platform):
    utilities = (root / "yt_dlp/utils/_utils.py").read_text()
    writer = textwrap.dedent((root / "yt_dlp/YoutubeDL.py").read_text())
    library = {"urllib": urllib}
    exec(compile(utilities, "_utils.py", "exec"), library)
    compiled = compile(writer, "YoutubeDL.py", "exec")
    def render(kind, title, address):
        files = {}
        class Output(io.StringIO):
            def __init__(self, name, newline):
                super().__init__(newline=newline)
                self.name = name
            def __exit__(self, *args):
                files[self.name] = self.getvalue()
                return super().__exit__(*args)
        def try_get(value, convert):
            try:
                return convert(value)
            except ValueError:
                return None
        ns = {**library, "info_dict": {"webpage_url":address}, "try_get":try_get,
              "self":SimpleNamespace(report_warning=lambda text:None, params={"overwrites":False},
                  to_screen=lambda text:None, _ensure_dir_exists=lambda name:True,
                  prepare_filename=lambda *args:title), "os":os,
              "replace_extension":lambda name,ext,*args,**kw:name+"."+ext,
              "to_high_limit_path":lambda name:name,
              "open":lambda name,mode,encoding,newline:Output(name,newline)}
        exec(compiled, ns)
        ns["_write_link_file"](kind)
        return files
    return {"render": render}
