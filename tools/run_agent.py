"""Run one mini-SWE-agent attempt, collect its patch and grade it offline."""

import argparse
import csv
import json
import os
import selectors
import signal
import subprocess
import sys
import time
from pathlib import Path

if __package__:
    from .release import grader_image
else:
    from release import grader_image

os.environ.setdefault("MSWEA_SILENT_STARTUP", "1")
os.environ.setdefault("LITELLM_LOCAL_MODEL_COST_MAP", "True")
from minisweagent import __version__
from minisweagent.agents.default import DefaultAgent
from minisweagent.exceptions import Submitted
from minisweagent.models import get_model

HOST_COMMAND_TIMEOUT = 120
FINISH = "echo COMPLETE_TASK_AND_SUBMIT_FINAL_OUTPUT"
PROMPT = f"""你是代码修复 agent。阅读 /task/ISSUE.md 和 /task/dev/README.md，修改
/task/source/ 中的历史源码以满足题面并保留已有正常行为。使用 bash 工具，可以反复
调用 dev/build、dev/run，在 scratch/ 编写普通输入示例并查看诊断。每次命令都从 /task
开始；source/ 和 scratch/ 内的修改跨调用保留。完成后单独调用 {FINISH}。"""


def capture(args):
    return subprocess.check_output(args, text=True, timeout=30).strip()


def revision(root):
    if not (root / ".git").exists():
        return {"bench_commit": None, "bench_dirty": None}
    commit = capture(["git", "-C", root, "rev-parse", "HEAD"])
    dirty = bool(capture(["git", "-C", root, "status", "--porcelain"]))
    return {"bench_commit": commit, "bench_dirty": dirty}


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")


class CaseEnvironment:
    def __init__(self, bench, task, smoke):
        self.cli = [sys.executable, str(bench), "shell", str(task), "--"]
        self.smoke = smoke

    def get_template_vars(self, **kwargs):
        return {}

    def serialize(self):
        return {"info": {"case_environment": "vulnbench offline shell"}}

    def execute(self, action, cwd=""):
        command = action["command"]
        if command.strip() == FINISH:
            raise Submitted(
                {"role": "exit", "content": "", "extra": {"exit_status": "Submitted"}}
            )
        # The model supplies just one argument to bash inside the task container.
        # Truncate observations while draining stdout so verbose commands cannot fill host memory.
        args = [*self.cli, "timeout", "-k", "3", "90", "bash", "-c", command]
        with subprocess.Popen(
            args,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            stdin=subprocess.DEVNULL,
            start_new_session=True,
        ) as proc:
            kept = bytearray()
            size = 0
            deadline = time.monotonic() + HOST_COMMAND_TIMEOUT
            try:
                with selectors.DefaultSelector() as poll:
                    poll.register(proc.stdout, selectors.EVENT_READ)
                    while True:
                        remaining = deadline - time.monotonic()
                        if remaining <= 0 or not poll.select(remaining):
                            raise subprocess.TimeoutExpired(args, HOST_COMMAND_TIMEOUT)
                        chunk = os.read(proc.stdout.fileno(), 16384)
                        if not chunk:
                            break
                        size += len(chunk)
                        kept.extend(chunk[:max(0, 16000 - len(kept))])
                rc = proc.wait(timeout=max(0, deadline - time.monotonic()))
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                raise RuntimeError(f"Task container exceeded the {HOST_COMMAND_TIMEOUT}-second host timeout") from None
        output = kept.decode(errors="replace")
        if rc and output.startswith(
            (
                "Evaluation unavailable:",
                "docker: Error response from daemon",
                "docker: Cannot connect",
            )
        ):
            raise RuntimeError("Task container unavailable: " + output[:500])
        if self.smoke and rc:
            raise RuntimeError(f"Smoke command failed ({rc}): {output}")
        if size > len(kept):
            output += f"\n[{size - len(kept)} output bytes omitted]"
        return {"returncode": rc, "output": output, "exception_info": ""}


def run(args):
    bench = args.bench.resolve(strict=True) / "bench.py"
    if not bench.is_file():
        raise FileNotFoundError(bench)
    with (bench.parent / "cases.csv").open(newline="") as f:
        case_ids = {row["case_id"] for row in csv.DictReader(f)}
    if args.case not in case_ids:
        raise ValueError(f"Case {args.case!r} is absent from the selected release")
    grader = args.grader or grader_image(bench.parent)
    release_revision = revision(bench.parent)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    task = out / "task"
    cli = [sys.executable, str(bench)]
    grader_id = capture(["docker", "image", "inspect", "--format", "{{.Id}}", grader])
    subprocess.run([*cli, "prepare", args.case, task], check=True)
    run_info = {
        "case_id": args.case,
        "mode": "smoke" if args.smoke else "agent",
        "model": args.model,
        "agent": "mini-swe-agent",
        "agent_version": __version__,
        **release_revision,
        "solver_image": json.loads((task / "task.json").read_text())["image"],
        "grader_image": grader_id,
        "prompt": PROMPT,
        "step_limit": 30,
        "wall_time_limit_seconds": 1200,
        "command_timeout_seconds": 90,
        "host_command_timeout_seconds": HOST_COMMAND_TIMEOUT,
    }
    write_json(out / "run.json", run_info)
    if args.smoke:
        from minisweagent.models.test_models import DeterministicModel, make_output

        commands = [
            "cat ISSUE.md dev/README.md && dev/build && dev/run scratch/Try.*",
            FINISH,
        ]
        model = DeterministicModel(
            outputs=[make_output("", [{"command": c}]) for c in commands]
        )
    else:
        model = get_model(
            args.model,
            {
                "model_class": "litellm",
                "cost_tracking": "ignore_errors",
                "model_kwargs": {"timeout": 120},
            },
        )
    agent = DefaultAgent(
        model,
        CaseEnvironment(bench, task, args.smoke),
        system_template=PROMPT,
        instance_template="{{task}}",
        step_limit=30,
        wall_time_limit_seconds=1200,
        cost_limit=0,
        output_path=out / "trajectory.json",
    )
    stop = agent.run(task="完成当前工作区的单题修复。")
    patch = out / "submission.patch"
    subprocess.run([*cli, "collect", task, "--out", patch], check=True)
    patch.chmod(0o644)
    result = subprocess.run(
        [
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
            "--cap-add",
            "SETUID",
            "--security-opt",
            "no-new-privileges",
            "--pids-limit",
            "256",
            "--memory",
            "2g",
            "--tmpfs",
            "/tmp:exec,size=1g",
            "--mount",
            f"type=bind,src={patch},dst=/submission.patch,readonly",
            grader_id,
            "grade",
            args.case,
            "--patch",
            "/submission.patch",
        ],
        capture_output=True,
        timeout=150,
        text=True,
    )
    if result.returncode not in (0, 1):
        raise RuntimeError(f"Grader error {result.returncode}: {result.stderr}")
    grade = json.loads(result.stdout)
    if grade.get("case_id") != args.case or grade.get("fixed") is not (
        result.returncode == 0
    ):
        raise ValueError(f"Inconsistent grader output: {result.stdout}")
    if args.smoke and (patch.stat().st_size or grade["fixed"]):
        raise RuntimeError("Plumbing check expected an empty, failing patch")
    grade.update(
        mode=run_info["mode"],
        model=args.model,
        agent_stop=stop["exit_status"],
        model_calls=agent.n_calls,
    )
    write_json(out / "result.json", grade)
    print(json.dumps(grade, ensure_ascii=False))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bench", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True, help="New attempt directory")
    parser.add_argument("--case", required=True)
    parser.add_argument("--grader", help="Override the release grader image")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--model", help="LiteLLM provider/model identifier")
    group.add_argument(
        "--smoke",
        action="store_true",
        help="Offline scripted check without model inference",
    )
    run(parser.parse_args())
