"""Run a Python component scenario outside the process which decides its grade."""

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path


def observe(root, scenario, *args):
    from support import asset
    # Only plain JSON data crosses this boundary. In particular an exit code,
    # printed diagnostic or candidate-defined object is never a successful check.
    with tempfile.TemporaryFile() as result:
        command = [
            sys.executable,
            "-IB",
            str(asset("observations.py")),
            str(root),
            scenario,
            str(result.fileno()),
        ]
        child = subprocess.run(
            command,
            input=json.dumps(args),
            text=True,
            pass_fds=(result.fileno(),),
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            timeout=30,
        )
        if child.returncode:
            raise RuntimeError(f"Component observation failed: {child.stderr[-1600:]}")
        result.seek(0)
        data = result.read(65537)
        if len(data) > 65536:
            raise ValueError("Oversized component observation")
        return json.loads(data)


def adapter_results(root, case, platform, calls):
    values = observe(root, "adapter_calls", case, platform, calls)
    if not isinstance(values, list) or len(values) != len(calls):
        raise ValueError("Incomplete adapter observation")
    return values


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from python_scenarios import SCENARIOS

    root, name, fd = sys.argv[1:]
    args = json.load(sys.stdin)
    value = SCENARIOS[name](Path(root), *args)
    with os.fdopen(int(fd), "w") as out:
        json.dump(value, out, allow_nan=False)
