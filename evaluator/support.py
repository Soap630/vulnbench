"""Utilities for private, offline component checks."""

import importlib.util
import subprocess
from pathlib import Path

from component import body, source


ADAPTERS = Path(__file__).resolve().parents[1] / "model_env" / "cases"


def adapter(case):
    spec = importlib.util.spec_from_file_location(
        "case_recipe", ADAPTERS / case / "recipe.py"
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class ContractFailure(AssertionError):
    """The component ran but violated its public contract."""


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
