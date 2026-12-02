import contextlib
import logging
import subprocess
import textwrap
import unittest.mock
from types import SimpleNamespace

def load(root, platform):
    fragment = (root / "git/cmd.py").read_text()
    code = compile(textwrap.dedent(fragment), "cmd.py", "exec")
    def launch(command, previous, fail=False):
        key = "NoDefaultCurrentDirectoryInExePath"
        caller = {} if previous is None else {key:previous}
        seen = []
        def record(argv, **options):
            seen.append((argv, caller.get(key), options["env"].get(key)))
            if fail:
                raise FileNotFoundError("fixture executable unavailable")
            return object()
        values = dict(os=SimpleNamespace(environ=caller), env={}, is_win=platform=="windows",
            is_posix=platform!="windows", subprocess=subprocess, unittest=unittest, contextlib=contextlib,
            is_win32=platform=="windows", self=SimpleNamespace(_environment={}, USE_SHELL=False),
            subprocess_kwargs={}, stdin=None, PIPE=-1, DEVNULL=-3, with_stdout=True, cwd="Notes",
            kill_after_timeout=None, command=command, redacted_command=command, istream=None,
            shell=None, universal_newlines=False, PROC_CREATIONFLAGS=0, Popen=record,
            GitCommandNotFound=LookupError, log=logging.getLogger("fixture"))
        try:
            exec(code,values)
        except LookupError:
            pass
        return seen,caller.get(key)
    return {"launch":launch}
