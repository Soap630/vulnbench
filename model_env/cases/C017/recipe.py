from component import definitions, find

from types import SimpleNamespace as NS


def load(root, platform):
    events = []

    def record(name):
        def call(*args, **kwargs):
            events.append((name, args, kwargs))

        return call

    os = NS(
        path=NS(exists=lambda p: True),
        startfile=record("startfile"),
        system=record("system"),
    )
    env = definitions(
        find(root, "ImageShow.py"),
        {"Viewer", "WindowsViewer"},
        dict(
            os=os,
            sys=NS(platform="win32", executable="python"),
            shutil=NS(),
            subprocess=NS(CREATE_NO_WINDOW=0, Popen=record("Popen")),
        ),
    )
    return dict(viewer=env["WindowsViewer"](), events=events)
