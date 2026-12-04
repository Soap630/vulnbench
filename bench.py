"""Historical component repair benchmark."""

import argparse
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CASES = {p.name: p for p in sorted((ROOT / "cases").glob("C[0-9][0-9][0-9]"))}
NATIVE = {191, 83, 96, 227, 241, 226, 97, 245, 176, 238, 65, 120, 132, 134, 136, 165, 221, 222, 344}
RUST = {172, 195, 70, 149, 150, 157, 186, 346, 55, 74, 80, 109, 193, 331, 343}
JAVA = {203, 208, 207, 338, 324, 325, 327, 1, 22, 116, 123, 126, 248}
NODE = {31, 62, 138, 219, 251, 30, 21, 199, 202, 35, 143, 192, 85, 164, 215, 349, 82, 130, 11, 272, 10, 17, 18, 19, 27, 47, 87, 252}
FULL = {"git", "node", "rustc", "rustdoc", "g++", "go", "java"}


def env():
    e = os.environ.copy()
    paths = [ROOT / ".tools" / v / "bin" for v in ("rust", "go", "node")]
    e["PATH"] = os.pathsep.join([*(str(p) for p in paths if p.is_dir()), e["PATH"]])
    e.update(
        GOPROXY="off",
        GOSUMDB="off",
        GOTOOLCHAIN="local",
        GOENV="off",
        GOFLAGS="-mod=readonly -buildvcs=false",
        GOWORK="off",
        PYTHONDONTWRITEBYTECODE="1",
    )
    e.setdefault(
        "GOCACHE", str(Path(tempfile.gettempdir()) / f"vulnbench-go-{os.getuid()}")
    )
    e.pop("PYTHONOPTIMIZE", None)
    e.pop("NODE_OPTIONS", None)
    return e


def doctor(required):
    if (
        sys.version_info < (3, 12)
        or sys.platform != "linux"
        or platform.machine() != "x86_64"
    ):
        raise RuntimeError("Use Linux x86_64 and Python 3.12+ for this release")
    versions = {"python": platform.python_version()}
    commands = {
        "go": ["go", "version"],
        "java": ["java", "-m", "jdk.compiler/com.sun.tools.javac.Main", "-version"],
    }
    for name in sorted(required):
        p = subprocess.run(
            commands.get(name, [name, "--version"]),
            env=env(),
            capture_output=True,
            text=True,
            timeout=15,
        )
        if p.returncode:
            raise RuntimeError(f"{name} unavailable; see the runtime instructions")
        versions[name] = (p.stdout or p.stderr).splitlines()[0].strip()
        minimum = {
            "go": (1, 23),
            "rustc": (1, 85),
            "rustdoc": (1, 85),
            "java": (21, 0),
            "node": (24, 0),
            "g++": (11, 0),
            "git": (2, 0),
        }
        found = re.search(r"(\d+)\.(\d+)", versions[name])
        if not found or tuple(map(int, found.groups())) < minimum[name]:
            raise RuntimeError(f"Incompatible {name}: {versions[name]}")
    return versions


def metadata(k):
    manifest = ROOT / "private" / k / "provenance.json"
    if manifest.is_file():
        return json.loads(manifest.read_text())
    return json.loads((ROOT / "grading-index.json").read_text())[k]


def hashes(source):
    files = {}
    for p in source.rglob("*"):
        if p.is_symlink():
            raise ValueError("Symlinks are outside the component workspace")
        if p.is_file():
            files[p.relative_to(source).as_posix()] = hashlib.sha256(
                p.read_bytes()
            ).hexdigest()
    return files


def requirements(group):
    # The C081 Node adapter also compiles its worker preference component.
    return {"git"} | ({"g++"} if group == 85 else set()) | ({"rustdoc"} if group == 109 else set()) | (
        {"g++"}
        if group in NATIVE
        else {"rustc"}
        if group in RUST
        else {"java"}
        if group in JAVA
        else {"node"}
        if group in NODE
        else {"go"}
        if group in {119, 211, 127, 154, 230, 311, 319}
        else set()
    )


def run_case(k, patch=None, expected=None):
    meta = metadata(k)
    with tempfile.TemporaryDirectory(prefix=k + "-") as tmp:
        wd = Path(tmp) / "source"
        shutil.copytree(CASES[k] / "source", wd)
        base = {name: v["sha256"] for name, v in meta["files"]["base"].items()}
        if hashes(wd) != base:
            raise RuntimeError(f"{k} baseline source checksum mismatch")
        if patch is not None and patch.stat().st_size:
            p = subprocess.run(
                [
                    "git",
                    "apply",
                    "--binary",
                    "--whitespace=nowarn",
                    str(patch.resolve()),
                ],
                cwd=wd,
                env={**env(), "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1",
                     "GIT_CEILING_DIRECTORIES": tmp},
                capture_output=True,
                timeout=30,
            )
            if p.returncode:
                return "patch_error", p.stderr.decode(errors="replace")
        if expected is not None:
            desired = {name: v["sha256"] for name, v in meta["files"][expected].items()}
            if hashes(wd) != desired:
                raise RuntimeError(f"{k} {expected} source checksum mismatch")
        else:
            try:
                hashes(wd)
            except ValueError as exc:
                return "patch_error", str(exc)
        try:
            p = subprocess.run(
                [
                    sys.executable,
                    "-EsB",
                    str(ROOT / "evaluator" / "worker.py"),
                    str(meta["group"]),
                    str(wd),
                    k,
                ],
                env=env(),
                cwd=tmp,
                text=True,
                capture_output=True,
                timeout=90,
            )
        except subprocess.TimeoutExpired:
            return "timeout", "Component timed out"
        last_line = p.stdout.splitlines()[-1:]
        if p.returncode == 0 and last_line == ["checks completed"]:
            return "pass", ""
        if p.returncode == 1 and last_line == ["contract failure"]:
            return "contract_failure", p.stderr.strip()
        if p.returncode == 3 and last_line == ["component timeout"]:
            return "timeout", p.stderr.strip()
        return "build_or_runtime_error", p.stderr.strip() or "Grading worker did not complete its checks"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("doctor")
    export = sub.add_parser("export")
    export.add_argument("case", choices=CASES)
    export.add_argument("dest", type=Path)
    export.add_argument("--with-dev", action="store_true", help="Include the public build and example workspace")
    grade = sub.add_parser("grade")
    grade.add_argument("case", choices=CASES)
    grade.add_argument("--verbose", action="store_true", help="Include the grading status in the JSON result")
    grade.add_argument("--patch", required=True, type=Path)
    verify = sub.add_parser("verify")
    verify.add_argument("--case", choices=CASES)
    verify.add_argument("--report", type=Path)
    build = sub.add_parser("build-model-image")
    build.add_argument("--ca-file", type=Path)
    prepare = sub.add_parser("prepare")
    prepare.add_argument("case", choices=CASES)
    prepare.add_argument("dest", type=Path)
    shell = sub.add_parser("shell")
    shell.add_argument("task", type=Path)
    shell.add_argument("command", nargs=argparse.REMAINDER)
    collect = sub.add_parser("collect")
    collect.add_argument("task", type=Path)
    collect.add_argument("--out", required=True, type=Path)
    if (ROOT / "vm_build.py").is_file():
        import vm_build

        vm_build.register(sub)
    if (ROOT / "vm_eval.py").is_file():
        import vm_eval

        vm_eval.register(sub)
    args = parser.parse_args()
    if args.cmd == "vm-build":
        return vm_build.run(args)
    if args.cmd in {"vm-build-image", "vm-prepare", "vm-shell", "vm-collect", "vm-grade"}:
        return vm_eval.run(args)
    if args.cmd in {"build-model-image", "prepare", "shell", "collect"}:
        import model_workspace as model

        if args.cmd == "build-model-image":
            model.build_image(args.ca_file)
        elif args.cmd == "prepare":
            model.prepare(args.case, args.dest)
        elif args.cmd == "shell":
            return model.shell(args.task, args.command)
        else:
            model.collect(args.task, args.out)
        return 0
    if args.cmd == "doctor":
        print(json.dumps(doctor(FULL), ensure_ascii=False, indent=2))
        return 0
    if args.cmd == "export":
        if args.with_dev:
            from model_workspace import export_with_dev
            export_with_dev(args.case, args.dest)
        else:
            shutil.copytree(CASES[args.case], args.dest)
        return 0
    if args.cmd == "grade":
        doctor(requirements(metadata(args.case)["group"]))
        status, _ = run_case(args.case, args.patch)
        fixed = status == "pass"
        result = {"case_id": args.case, "fixed": fixed}
        if args.verbose:
            result["status"] = status
        print(json.dumps(result))
        return 0 if fixed else 1
    if not (ROOT / "private").is_dir():
        raise RuntimeError("Reference verification requires the verifier image or a maintainer checkout")
    ids = [args.case] if args.case else list(CASES)
    tools = set().union(*(requirements(metadata(k)["group"]) for k in ids))
    versions = doctor(tools)
    results = []
    for k in ids:
        ref = ROOT / "private" / k / "reference.patch"
        before, detail_old = run_case(k, expected="base")
        after, detail_new = run_case(k, ref, expected="fixed")
        accepted = before == "contract_failure" and after == "pass"
        row = {
            "case_id": k,
            "group": metadata(k)["group"],
            "before": before,
            "after": after,
            "accepted": accepted,
        }
        results.append(row)
        print(k, before, after, flush=True)
        if not accepted:
            print((detail_old + "\n" + detail_new)[-1800:], file=sys.stderr)
    if args.report:
        args.report.write_text(
            json.dumps({"runtime": versions, "cases": results}, indent=2) + "\n"
        )
    return 0 if all(row["accepted"] for row in results) else 2


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as exc:
        print(f"Evaluation unavailable: {exc}", file=sys.stderr)
        sys.exit(2)
