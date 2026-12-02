"""Utilities for private, offline component checks."""

import importlib.util
import json
import os
import tempfile
import subprocess
from pathlib import Path

from component import body, source


REPOSITORY = Path(__file__).absolute().parents[1]
ADAPTERS = REPOSITORY / "model_env" / "cases"


def asset(name):
    directory = os.environ.get("VULNBENCH_PROBE_DIR", Path(__file__).parent)
    return Path(directory) / name


def adapter(case):
    spec = importlib.util.spec_from_file_location(
        "case_recipe", ADAPTERS / case / "recipe.py"
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class ContractFailure(AssertionError):
    """The component ran but violated its public contract."""


def same_json(first, second):
    return json.dumps(first, sort_keys=True) == json.dumps(second, sort_keys=True)


def require(value, message):
    if not value:
        raise ContractFailure(message)


def run_process(command, cwd, *, compiling=False):
    if compiling:
        proc = subprocess.run(command, cwd=cwd, capture_output=True, text=True, errors="replace", timeout=30)
        if proc.returncode:
            raise RuntimeError(f"Compilation failed: {(proc.stderr or proc.stdout)[-1600:]}")
        return
    if probe_result(command, cwd) != ["complete"]:
        raise RuntimeError("Probe did not complete its assertions")


def probe_result(command, cwd, timeout=30):
    """Read only the probe's result channel; stdout is available for ordinary logs."""
    with tempfile.NamedTemporaryFile() as result:
        proc = subprocess.run(command, cwd=cwd, env={**os.environ, "VULNBENCH_RESULT": result.name},
                              capture_output=True, text=True, errors="replace", timeout=timeout)
        if proc.returncode:
            detail = (proc.stderr or proc.stdout)[-1600:]
            if "CONTRACT:" in detail:
                raise ContractFailure(detail)
            raise RuntimeError(f"Component execution failed: {detail}")
        data = result.read(65537)
        if not data or len(data) > 65536:
            raise ValueError("Missing or oversized probe result")
        return data.decode("utf-8").splitlines()
