"""Prepare only the active case's public runtime and probe, then drop the controller UID."""

import ctypes
import os
import re
import shutil
from pathlib import Path

LEGACY_PROBES = {
    **dict.fromkeys(("C002", "C003", "C004", "C005", "C011"), "node_checks.cjs"),
    "C039": "directory_cache.cjs", "C047": "command_provider.go", "C048": "desktop_links.cjs",
    "C049": "IdentifierProbe.java", "C050": "package_index.cjs", "C052": "MemberNames.java",
}


def enter_case(case, source):
    if os.geteuid() != 0 or os.getegid() != 65534 or set(os.getgroups()) - {65534}:
        raise RuntimeError("Use the grader image user and grant only SETUID to its controller")
    if not re.fullmatch(r"C[0-9]{3}", case):
        raise ValueError("Invalid case identifier")
    origin = Path(__file__).absolute().parent
    workspace = source.parent
    assets = workspace / "runtime" / "evaluator"
    assets.mkdir(parents=True)
    (assets.parent / "model_env").symlink_to(origin.parent / "model_env", target_is_directory=True)
    files = ["component.py", "observations.py", "python_scenarios.py", "support.py"]
    if case in LEGACY_PROBES:
        files.append(LEGACY_PROBES[case])
    for probe in origin.glob(f"batch*_probes/{case}.*"):
        files.append(probe.relative_to(origin))
    files.extend(p.relative_to(origin) for p in (origin / "probe_io").iterdir() if p.is_file())
    for name in files:
        target = assets / name
        target.parent.mkdir(exist_ok=True)
        shutil.copyfile(origin / name, target)
        target.chmod(0o444)
    # Some kernels inherit a restrictive umask. Grant traversal only on these fresh paths.
    for path in (workspace, assets.parent, assets, *[p for p in assets.iterdir() if p.is_dir()]):
        path.chmod(0o755)
    os.environ["VULNBENCH_PROBE_DIR"] = str(assets)
    os.setresuid(65534, 65534, 65534)
    # Other processes running as the candidate UID must not inspect the decision process.
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.prctl(4, 0, 0, 0, 0) != 0:  # PR_SET_DUMPABLE
        raise OSError(ctypes.get_errno(), "Cannot protect the grading worker")
    if os.access(origin / "worker.py", os.R_OK):
        raise RuntimeError("Private grading modules are readable by the candidate user")
