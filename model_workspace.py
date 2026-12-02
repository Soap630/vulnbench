"""Host-side lifecycle of an isolated, single-case model workspace."""

import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DEV = ROOT / "model_env"
IMAGE = "vulnbench-model:batch1"


def build_image(ca=None):
    with tempfile.TemporaryDirectory() as tmp:
        for name in ("Dockerfile", "setup_runtime.py"):
            shutil.copy2(ROOT / name, tmp)
        cmd = ["docker", "build", "--platform", "linux/amd64", "--target", "model", "-t", IMAGE]
        if ca:
            cmd += ["--secret", f"id=build-ca,src={ca.resolve(strict=True)}"]
        subprocess.run([*cmd, tmp], check=True)


def image_id(image):
    info = json.loads(subprocess.check_output(["docker", "image", "inspect", image]))[0]
    if (info["Config"].get("Labels") or {}).get("org.vulnbench.role") != "model-dev-v1":
        raise ValueError("Expected the model development image; run build-model-image")
    return info["Id"]


def git(cwd, *args):
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(
        GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull, GIT_TERMINAL_PROMPT="0"
    )
    return subprocess.check_output(
        [
            "git",
            "-c",
            "core.hooksPath=/dev/null",
            "-c",
            "core.autocrlf=false",
            "-c",
            "core.filemode=true",
            *args,
        ],
        cwd=cwd,
        env=env,
    )


def baseline(cwd):
    git(cwd, "init", "-q", "--template=")
    git(cwd, "add", "-f", "--", ".")
    git(
        cwd,
        "-c",
        "user.name=Benchmark",
        "-c",
        "user.email=benchmark@localhost",
        "commit",
        "-qm",
        "Initial component snapshot",
    )


def populate_workspace(case, task):
    shutil.copytree(ROOT / "cases" / case, task)
    dev = task / "dev"
    shutil.copytree(
        DEV / "common", dev, ignore=shutil.ignore_patterns("__pycache__")
    )
    shutil.copy2(ROOT / "evaluator/component.py", dev)
    shutil.copytree(
        DEV / "cases" / case,
        dev,
        dirs_exist_ok=True,
        ignore=shutil.ignore_patterns("__pycache__"),
    )
    scratch = task / "scratch"
    scratch.mkdir()
    (example,) = dev.glob("example.*")
    example.rename(scratch / ("Try" + example.suffix))


def export_with_dev(case, dest):
    dest = dest.absolute()
    if dest.exists() or dest.is_symlink():
        raise FileExistsError(dest)
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        task = Path(tmp) / "task"
        populate_workspace(case, task)
        task.rename(dest)


def prepare(case, dest):
    image = image_id(IMAGE)
    dest = dest.absolute()
    if dest.exists() or dest.is_symlink():
        raise FileExistsError(dest)
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        task = Path(tmp) / "task"
        populate_workspace(case, task)
        baseline(task / "source")
        (task / "task.json").write_text(
            json.dumps({"case": case, "image": image}) + "\n"
        )
        if os.getuid() == 0:
            # A root-run maintainer still gives the container an unprivileged identity.
            for mount in ("ISSUE.md", "licenses", "dev", "source", "scratch"):
                target = task / mount
                os.chown(target, 65534, 65534)
                for path in target.rglob("*"):
                    os.chown(path, 65534, 65534)
        task.rename(dest)


def shell(task, command):
    task = task.resolve(strict=True)
    meta = json.loads((task / "task.json").read_text())
    image = image_id(meta["image"])
    uid, gid = os.getuid(), os.getgid()
    if uid == 0:
        uid, gid = 65534, 65534
    args = [
        "docker",
        "run",
        "--rm",
        "--platform",
        "linux/amd64",
        "--network",
        "none",
        "--read-only",
        "--cap-drop",
        "ALL",
        "--security-opt",
        "no-new-privileges",
        "--pids-limit",
        "256",
        "--memory",
        "2g",
        "--tmpfs",
        "/tmp:exec,size=1g",
        "--user",
        f"{uid}:{gid}",
        "-i",
    ]
    if sys.stdin.isatty() and sys.stdout.isatty():
        args.append("-t")
    for name, writable in (
        ("ISSUE.md", False),
        ("licenses", False),
        ("dev", False),
        ("source", True),
        ("scratch", True),
        ("source/.git", False),
    ):
        path = task / name
        if path.resolve(strict=True) != path or "," in str(path):
            raise ValueError(f"Unsupported task mount: {path}")
        args.extend(
            [
                "--mount",
                f"type=bind,src={path},dst=/task/{name}"
                + ("" if writable else ",readonly"),
            ]
        )
    if command[:1] == ["--"]:
        command = command[1:]
    return subprocess.run([*args, image, *(command or ["/bin/bash"])]).returncode


def collect(task, output):
    task = task.resolve(strict=True)
    meta = json.loads((task / "task.json").read_text())
    case = meta["case"]
    if case not in {p.name for p in (ROOT / "cases").glob("C[0-9][0-9][0-9]")}:
        raise ValueError("Unknown case in task metadata")
    source = task / "source"
    if (
        source.is_symlink()
        or not source.is_dir()
        or output.resolve().is_relative_to(source)
    ):
        raise ValueError("Expected a source directory and an external patch output")
    # Compare against the trusted release. Never read Git config, hooks or an index supplied by a candidate.
    with tempfile.TemporaryDirectory() as tmp:
        wd = Path(tmp) / "source"
        shutil.copytree(ROOT / "cases" / case / "source", wd)
        baseline(wd)
        for p in wd.iterdir():
            if p.name != ".git":
                shutil.rmtree(p) if p.is_dir() else p.unlink()
        for base, dirs, files in os.walk(source):
            for name in dirs.copy() + files:
                p = Path(base) / name
                if p == source / ".git" and name in dirs:
                    dirs.remove(name)
                    continue
                mode = p.lstat().st_mode
                if name.casefold() == ".git" or not (
                    stat.S_ISDIR(mode) or stat.S_ISREG(mode)
                ):
                    raise ValueError(
                        f"Unsupported source entry: {p.relative_to(source)}"
                    )
                dest = wd / p.relative_to(source)
                if stat.S_ISDIR(mode):
                    dest.mkdir()
                else:
                    shutil.copy2(p, dest)
        git(wd, "add", "-f", "-A", "--", ".")
        patch = git(
            wd, "diff", "--cached", "--binary", "--no-ext-diff", "--no-textconv", "HEAD"
        )
    output.write_bytes(patch)
