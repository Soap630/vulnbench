"""Utilities for private, offline component checks."""

import subprocess

from component import ComponentError as ContractFailure
from component import body, definitions, find, source


def require(value, message):
    if not value:
        raise ContractFailure(message)


def run_process(command, cwd, *, compiling=False):
    p = subprocess.run(command, cwd=cwd, capture_output=True, text=True, timeout=30)
    if p.returncode:
        detail = (p.stderr or p.stdout)[-1600:]
        if not compiling and "CONTRACT:" in detail:
            raise ContractFailure(detail)
        raise RuntimeError(f"Component failed to compile or run: {detail}")
