from component import definitions, find

from types import SimpleNamespace as NS
import ast
import functools
import os


def load(root, platform):
    media = NS(
        video=["mp4"],
        audio=["mp3"],
        manifests=[],
        storyboards=[],
        subtitles=[],
        thumbnails=["png"],
    )
    helpers = definitions(
        find(root, "_utils.py"),
        {"_UnsafeExtensionError", "_change_extension"},
        dict(os=os, MEDIA_EXTENSIONS=media),
    )

    tree = ast.parse(find(root, "YoutubeDL.py").read_text())
    caller = next(
        node
        for node in ast.walk(tree)
        if isinstance(node, ast.FunctionDef) and node.name == "_write_link_file"
    )
    program = compile(
        ast.Module(body=[caller], type_ignores=[]), "YoutubeDL.py", "exec"
    )

    def link_names(filename, link_type):
        names = []
        context = dict(
            info_dict={
                "webpage_url": "https://example.invalid/",
                "ext": filename.rsplit(".", 1)[-1],
            },
            iri_to_uri=str,
            try_get=lambda v, f: f(v),
            LINK_TEMPLATES=dict.fromkeys(("url", "desktop", "webloc"), ""),
            replace_extension=functools.partial(helpers["_change_extension"], False),
            self=NS(
                prepare_filename=lambda *_: filename,
                _ensure_dir_exists=lambda name: names.append(name) or False,
            ),
        )
        exec(program, context)
        context["_write_link_file"](link_type)
        return names

    return {**helpers, "link_names": link_names}
