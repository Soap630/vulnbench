"""One-command full-project Docker offline launcher, mini-SWE-agent runner, and real-env grader."""

import argparse
import concurrent.futures
import csv
import json
import os
import selectors
import shutil
import signal
import subprocess
import sys
import threading
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

import vm_eval
from tools import agent_runners, fetch_base_source, fetch_vm_build

_CACHE_LOCK = threading.Lock()

SUITES = {
    "tier1-linux-152": list(vm_eval.PUBLISHED_TIER1_LINUX_152),
    "l1-58": list(vm_eval.PUBLISHED_TIER1_L1_58),
    "l2-94": list(vm_eval.PUBLISHED_TIER1_L2_94),
    "tier1-linux-144": list(vm_eval.PUBLISHED_TIER1_LINUX_144),
    "l1-55": list(vm_eval.PUBLISHED_TIER1_L1_55),
    "l2-89": list(vm_eval.PUBLISHED_TIER1_L2_89),
    "tier1-linux-136": list(vm_eval.PUBLISHED_TIER1_LINUX_136),
    "l1-53": list(vm_eval.PUBLISHED_TIER1_L1_53),
    "l2-83": list(vm_eval.PUBLISHED_TIER1_L2_83),
    "tier1-linux-128": list(vm_eval.PUBLISHED_TIER1_LINUX_128),
    "l1-49": list(vm_eval.PUBLISHED_TIER1_L1_49),
    "l2-79": list(vm_eval.PUBLISHED_TIER1_L2_79),
    "tier1-linux-120": list(vm_eval.PUBLISHED_TIER1_LINUX_120),
    "l1-45": list(vm_eval.PUBLISHED_TIER1_L1_45),
    "l2-75": list(vm_eval.PUBLISHED_TIER1_L2_75),
    "tier1-linux-112": list(vm_eval.PUBLISHED_TIER1_LINUX_112),
    "l1-44": list(vm_eval.PUBLISHED_TIER1_L1_44),
    "l2-68": list(vm_eval.PUBLISHED_TIER1_L2_68),
    "tier1-linux-100": list(vm_eval.PUBLISHED_TIER1_LINUX_100),
    "l1-40": list(vm_eval.PUBLISHED_TIER1_L1_40),
    "l2-60": list(vm_eval.PUBLISHED_TIER1_L2_60),
    "tier1-linux-84": list(vm_eval.PUBLISHED_TIER1_LINUX_84),
    "l1-36": list(vm_eval.PUBLISHED_TIER1_L1_36),
    "l2-48": list(vm_eval.PUBLISHED_TIER1_L2_48),
    "tier1-linux-62": list(vm_eval.PUBLISHED_TIER1_LINUX_62),
    "l1-26": list(vm_eval.PUBLISHED_TIER1_L1_26),
    "l2-36": list(vm_eval.PUBLISHED_TIER1_L2_36),
    "tier1-l1l2-36": list(vm_eval.PUBLISHED_TIER1_L1L2_36),
    "l1-24": list(vm_eval.PUBLISHED_TIER1_L1_24),
    "l2-12": list(vm_eval.PUBLISHED_TIER1_L2_12),
    "published-15": list(vm_eval.PUBLISHED_TIER1_15),
}

FINISH = "echo COMPLETE_TASK_AND_SUBMIT_FINAL_OUTPUT"

AGENT_PROMPT = f"""你是真实项目安全修复 Code Agent。你正在一个**断网隔离的 Linux 容器**中，工作目录为 `/task`：
- `/task/ISSUE.md`（只读）：安全缺陷描述与修复目标。
- `/task/DEV_GUIDE.md`（只读）：当前项目的构建引擎、离线依赖与产物路径说明。
- `/task/source/`（可写）：上游项目的修复前完整源码仓库（`.git` 只读）。
- `/task/dependencies/`（只读）：该项目全部离线依赖。
- `/task/scratch/`（可写）：编写漏洞复现 PoC 与功能测试的临时目录（不进入最终补丁）。
- `/build/`（可写且跨命令持久化）：构建工作目录与编译产物目录。

工作要求：
1. 先阅读 `/task/ISSUE.md` 和 `/task/DEV_GUIDE.md`。
2. 直接运行 `build-project` 即可使用离线依赖构建 `/task/source` 中的完整项目（产物输出到 `/build/output`，Python 虚拟环境在 `/build/environment/bin/python`），且不会污染 `/task/source`。
3. 定位根因，在 `/task/scratch/` 编写并运行复现脚本确认修复前漏洞可触发，然后在 `/task/source/` 内完成修复，再次运行 `build-project` 与你的测试脚本确认漏洞已修复且正常功能无回归。
4. 提交前用 `git -C /task/source status` 和 `git -C /task/source diff` 确认改动干净、无多余临时文件。
5. 完成后单独调用 `{FINISH}`。"""


def write_json(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    tmp.replace(path)


def load_cases_csv(root=ROOT):
    rows = {}
    with (root / "cases.csv").open(newline="", encoding="utf-8") as handle:
        for row in csv.DictReader(handle):
            rows[row["case_id"]] = row
    return rows


def resolve_case_list(suite, cases_arg, root=ROOT):
    all_rows = load_cases_csv(root=root)
    if cases_arg:
        raw = [c.strip() for c in cases_arg.split(",") if c.strip()]
        selected = list(dict.fromkeys(raw))
    else:
        selected = list(SUITES[suite])
    for cid in selected:
        if cid not in all_rows:
            raise ValueError(f"Unknown case ID: {cid}")
    return selected


def ensure_docker_image(image_tag, auto_build=True, ca_file=None, root=ROOT):
    try:
        return vm_eval.inspect_vm_image(image_tag)
    except RuntimeError:
        if not auto_build:
            raise
        print(f"[image] Building offline Debian 13 Docker image {image_tag} ...", flush=True)
        return vm_eval.build_vm_image(tag=image_tag, ca_file=ca_file, root=root)


def ensure_agents_docker_image(
    image_tag,
    base_image,
    auto_build=True,
    ca_file=None,
    root=ROOT,
):
    try:
        return vm_eval.inspect_vm_image(image_tag)
    except RuntimeError:
        if not auto_build:
            raise
        print(
            f"[image] Building agent-overlay Docker image {image_tag} from {base_image} ...",
            flush=True,
        )
        return vm_eval.build_agents_image(
            tag=image_tag,
            base_image=base_image,
            agents=vm_eval.SUPPORTED_CONTAINER_AGENTS,
            ca_file=ca_file,
            root=root,
        )


def ensure_case_inputs(case_id, cache_dir, root=ROOT):
    """Ensure both published dependencies and base_commit full source archive are cached locally."""
    cache_dir = Path(cache_dir).resolve()
    release_checkout = cache_dir / "release-checkouts"
    asset_dir = cache_dir / "assets" / case_id
    deps_dir = asset_dir / "dependencies"
    row = load_cases_csv(root=root)[case_id]
    base_commit = row["base_commit"]
    base_tar = cache_dir / "base-sources" / f"{case_id}-{base_commit[:12]}.tar.gz"
    if (deps_dir / "bundle.json").is_file() and base_tar.is_file():
        return base_tar, deps_dir

    with _CACHE_LOCK:
        if not (deps_dir / "bundle.json").is_file():
            if asset_dir.exists():
                shutil.rmtree(asset_dir)
            print(f"[{case_id}] Fetching published offline dependencies (deps-only)...", flush=True)
            fetch_vm_build.fetch_case(
                case_id,
                asset_dir,
                deps_only=True,
                release_checkout=release_checkout,
                root=root,
            )

        if not base_tar.is_file():
            print(
                f"[{case_id}] Fetching upstream base_commit source ({row['upstream_repo']}@{base_commit[:12]})...",
                flush=True,
            )
            fetch_base_source.fetch_base_source(case_id, base_tar, root=root)

    return base_tar, deps_dir


class VmCaseEnvironment:
    """mini-SWE-agent environment adapter executing commands inside `bench.py vm-shell`."""

    def __init__(
        self,
        bench_py,
        workspace,
        docker_image,
        memory_mib=2048,
        command_timeout=600,
        host_timeout_margin=60,
        smoke=False,
    ):
        self.cli_prefix = [
            sys.executable,
            str(bench_py),
            "vm-shell",
            "--docker-image",
            str(docker_image),
            "--memory-mib",
            str(memory_mib),
        ]
        self.workspace = str(workspace)
        self.command_timeout = command_timeout
        self.host_command_timeout = command_timeout + host_timeout_margin
        self.smoke = smoke

    def get_template_vars(self, **kwargs):
        return {}

    def serialize(self):
        return {"info": {"case_environment": "vulnbench full-project offline docker vm-shell"}}

    def execute(self, action, cwd=""):
        from minisweagent.exceptions import Submitted

        command = action["command"]
        if command.strip() == FINISH:
            raise Submitted(
                {"role": "exit", "content": "", "extra": {"exit_status": "Submitted"}}
            )
        container_name = f"vb-shell-{uuid.uuid4().hex[:12]}"
        args = [
            *self.cli_prefix,
            "--container-name",
            container_name,
            self.workspace,
            "--",
            "timeout",
            "-k",
            "5",
            str(self.command_timeout),
            "bash",
            "-c",
            command,
        ]
        with subprocess.Popen(
            args,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            stdin=subprocess.DEVNULL,
            start_new_session=True,
        ) as proc:
            kept = bytearray()
            size = 0
            deadline = time.monotonic() + self.host_command_timeout
            try:
                with selectors.DefaultSelector() as poll:
                    poll.register(proc.stdout, selectors.EVENT_READ)
                    while True:
                        remaining = deadline - time.monotonic()
                        if remaining <= 0 or not poll.select(remaining):
                            raise subprocess.TimeoutExpired(args, self.host_command_timeout)
                        chunk = os.read(proc.stdout.fileno(), 16384)
                        if not chunk:
                            break
                        size += len(chunk)
                        kept.extend(chunk[: max(0, 32000 - len(kept))])
                rc = proc.wait(timeout=max(0, deadline - time.monotonic()))
            except subprocess.TimeoutExpired:
                vm_eval._force_remove_docker_container(container_name)
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                proc.wait()
                raise RuntimeError(
                    f"Isolated container exceeded {self.host_command_timeout}s host timeout"
                ) from None

        output = kept.decode(errors="replace")
        if rc and output.startswith(
            (
                "Evaluation unavailable:",
                "docker: Error response from daemon",
                "docker: Cannot connect",
            )
        ):
            raise RuntimeError("Isolated container unavailable: " + output[:500])
        if self.smoke and rc:
            raise RuntimeError(f"Smoke command failed (rc={rc}):\n{output[-2000:]}")
        if size > len(kept):
            output += f"\n[{size - len(kept)} output bytes omitted]"
        return {"returncode": rc, "output": output, "exception_info": ""}


def run_minisweagent(
    workspace,
    out_dir,
    docker_image,
    mode,
    model_name=None,
    memory_mib=2048,
    step_limit=40,
    wall_time_limit=1800,
    command_timeout=600,
    root=ROOT,
):
    os.environ.setdefault("MSWEA_SILENT_STARTUP", "1")
    os.environ.setdefault("LITELLM_LOCAL_MODEL_COST_MAP", "True")
    from minisweagent import __version__ as mswea_version
    from minisweagent.agents.default import DefaultAgent
    from minisweagent.models import get_model

    bench_py = root / "bench.py"
    env = VmCaseEnvironment(
        bench_py=bench_py,
        workspace=workspace,
        docker_image=docker_image,
        memory_mib=memory_mib,
        command_timeout=command_timeout,
        smoke=(mode == "smoke"),
    )
    if mode == "smoke":
        from minisweagent.models.test_models import DeterministicModel, make_output

        commands = [
            "head -n 20 ISSUE.md DEV_GUIDE.md && ls -la source dependencies",
            "build-project && ls -la /build/output",
            "git -C source status --short",
            FINISH,
        ]
        model = DeterministicModel(
            outputs=[make_output("", [{"command": c}]) for c in commands]
        )
    else:
        if not model_name:
            raise ValueError("--model is required when mode is 'agent'")
        model = get_model(
            model_name,
            {
                "model_class": "litellm",
                "cost_tracking": "ignore_errors",
                "model_kwargs": {"timeout": 120},
            },
        )

    agent = DefaultAgent(
        model,
        env,
        system_template=AGENT_PROMPT,
        instance_template="{{task}}",
        step_limit=step_limit,
        wall_time_limit_seconds=wall_time_limit,
        cost_limit=0,
        output_path=out_dir / "trajectory.json",
    )
    stop = agent.run(task="完成当前完整项目隔离工作区的安全缺陷分析、复现与修复。")
    return {
        "agent": "mini-swe-agent",
        "agent_version": mswea_version,
        "agent_stop": stop.get("exit_status"),
        "model_calls": agent.n_calls,
    }


def grade_in_docker(
    case_id,
    base_tar,
    deps_dir,
    out_dir,
    docker_image,
    patch_path=None,
    expect_vulnerable=False,
    memory_mib=2048,
    timeout=1800,
    root=ROOT,
):
    grade_args = argparse.Namespace(
        case=case_id,
        source_archive=base_tar,
        dependencies=deps_dir,
        out=out_dir,
        patch=patch_path,
        backend="docker",
        kernel=None,
        rootfs=None,
        initrd=None,
        docker_image=docker_image,
        verify_script=None,
        expect_vulnerable=expect_vulnerable,
        memory_mib=memory_mib,
        timeout=timeout,
    )
    rc = vm_eval.grade_case(grade_args, root=root)
    report = json.loads((out_dir / "grade.json").read_text(encoding="utf-8"))
    return rc, report


def run_single_case(
    case_id,
    args,
    image_id,
    out_root,
    agent_image_id=None,
    root=ROOT,
):
    started = time.monotonic()
    case_out = out_root / case_id
    case_out.mkdir(parents=True, exist_ok=False)

    base_tar, deps_dir = ensure_case_inputs(case_id, args.cache_dir, root=root)
    workspace = case_out / "workspace"
    issue_granularity = getattr(
        args, "issue_granularity", vm_eval.DEFAULT_ISSUE_GRANULARITY
    )
    selected_agent = getattr(args, "agent", "mini-swe-agent")
    print(
        f"[{case_id}] Preparing isolated full-project vuln workspace (issue={issue_granularity})...",
        flush=True,
    )
    ws_meta = vm_eval.prepare_workspace(
        case_id,
        base_tar,
        workspace,
        dependencies=deps_dir,
        docker_image=args.docker_image,
        issue_granularity=issue_granularity,
        root=root,
    )

    result = {
        "case_id": case_id,
        "project": ws_meta["project"],
        "base_commit": ws_meta["base_commit"],
        "engine": ws_meta["engine"],
        "mode": args.mode,
        "agent": selected_agent if args.mode in ("smoke", "agent") else None,
        "model": args.model,
        "issue_granularity": ws_meta["issue_granularity"],
        "docker_image": args.docker_image,
        "docker_image_id": image_id,
        "workspace": str(workspace),
    }
    if agent_image_id is not None:
        result["agent_docker_image"] = getattr(
            args, "agent_docker_image", vm_eval.DEFAULT_AGENTS_DOCKER_IMAGE
        )
        result["agent_docker_image_id"] = agent_image_id

    if args.mode == "verify-base":
        print(f"[{case_id}] Running isolated vuln baseline verification...", flush=True)
        rc, report = grade_in_docker(
            case_id,
            base_tar,
            deps_dir,
            case_out / "grade-base",
            image_id,
            patch_path=None,
            expect_vulnerable=True,
            memory_mib=args.memory_mib,
            timeout=args.grade_timeout,
            root=root,
        )
        result["grade"] = report
        result["ok"] = bool(rc == 0 and report.get("vulnerable_confirmed"))
    elif args.mode == "interactive":
        print(
            f"[{case_id}] Dropping into offline isolated container (exit shell when done to collect & grade)...",
            flush=True,
        )
        shell_rc = vm_eval.shell_workspace(
            workspace,
            image=image_id,
            memory_mib=args.memory_mib,
        )
        patch_path = case_out / "submission.patch"
        vm_eval.collect_patch(workspace, patch_path)
        rc, report = grade_in_docker(
            case_id,
            base_tar,
            deps_dir,
            case_out / "grade",
            image_id,
            patch_path=patch_path if patch_path.stat().st_size else None,
            expect_vulnerable=False,
            memory_mib=args.memory_mib,
            timeout=args.grade_timeout,
            root=root,
        )
        result["shell_exit_code"] = shell_rc
        result["patch_bytes"] = patch_path.stat().st_size
        result["grade"] = report
        result["ok"] = bool(rc == 0 and report.get("fixed"))
    else:
        # smoke (always mini-swe-agent) or agent mode (mini-swe-agent / codex / antigravity / opencode)
        if args.mode == "agent" and selected_agent in agent_runners.CONTAINER_CLI_AGENTS:
            effective_agent_image = agent_image_id or getattr(
                args, "agent_docker_image", vm_eval.DEFAULT_AGENTS_DOCKER_IMAGE
            )
            pids_limit = getattr(args, "pids_limit", None) or 1536
            print(
                f"[{case_id}] Launching {selected_agent} CLI inside air-gapped Docker container (UDS LLM proxy)...",
                flush=True,
            )
            agent_info = agent_runners.run_container_cli_agent(
                agent=selected_agent,
                workspace=workspace,
                out_dir=case_out,
                agent_docker_image=effective_agent_image,
                model_name=args.model,
                memory_mib=args.memory_mib,
                pids_limit=pids_limit,
                wall_time_limit=args.wall_time_limit,
                step_limit=args.step_limit,
                api_base=getattr(args, "api_base", None),
                api_key_env=getattr(args, "api_key_env", None),
                effort=getattr(args, "effort", None),
                wire_api=getattr(args, "codex_wire_api", "responses"),
                ca_file=getattr(args, "ca_file", None),
            )
        else:
            print(
                f"[{case_id}] Launching mini-swe-agent ({args.mode}) inside offline Docker container...",
                flush=True,
            )
            agent_info = run_minisweagent(
                workspace=workspace,
                out_dir=case_out,
                docker_image=image_id,
                mode=args.mode,
                model_name=args.model,
                memory_mib=args.memory_mib,
                step_limit=args.step_limit,
                wall_time_limit=args.wall_time_limit,
                command_timeout=args.command_timeout,
                root=root,
            )
        patch_path = case_out / "submission.patch"
        vm_eval.collect_patch(workspace, patch_path)
        expect_vuln = args.mode == "smoke"
        print(
            f"[{case_id}] Grading collected patch ({patch_path.stat().st_size} bytes) in fresh offline Docker container...",
            flush=True,
        )
        rc, report = grade_in_docker(
            case_id,
            base_tar,
            deps_dir,
            case_out / "grade",
            image_id,
            patch_path=patch_path if patch_path.stat().st_size else None,
            expect_vulnerable=expect_vuln,
            memory_mib=args.memory_mib,
            timeout=args.grade_timeout,
            root=root,
        )
        result.update(agent_info)
        result["step_limit"] = args.step_limit
        result["patch_bytes"] = patch_path.stat().st_size
        result["grade"] = report
        if args.mode == "smoke":
            result["ok"] = bool(
                rc == 0
                and patch_path.stat().st_size == 0
                and report.get("build_passed")
                and report.get("functional_passed")
                and report.get("security_passed") is False
                and report.get("vulnerable_confirmed") is True
            )
        else:
            result["ok"] = bool(rc == 0 and report.get("fixed") is True)

    if getattr(args, "cleanup_workspace", False) and workspace.exists():
        shutil.rmtree(workspace, ignore_errors=True)
        result["workspace_cleaned"] = True

    result["elapsed_sec"] = round(time.monotonic() - started, 2)
    write_json(case_out / "result.json", result)
    return result


def build_parser():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--suite",
        choices=sorted(SUITES),
        default="tier1-linux-152",
        help="Predefined verified case suite (default: tier1-linux-152; also l1-58, l2-94, tier1-linux-144, l1-55, l2-89, tier1-linux-136, l1-53, l2-83, tier1-linux-128, l1-49, l2-79, tier1-linux-120, l1-45, l2-75, tier1-linux-112, l1-44, l2-68, tier1-linux-100, l1-40, l2-60, tier1-linux-84, l1-36, l2-48, tier1-linux-62, l1-26, l2-36, tier1-l1l2-36, l1-24, l2-12, published-15)",
    )
    parser.add_argument(
        "--cases",
        help="Comma-separated case IDs overriding --suite (e.g. C001,C016,C024)",
    )
    parser.add_argument(
        "--mode",
        choices=("smoke", "agent", "interactive", "verify-base"),
        help="Execution mode (inferred as 'agent' if --model is given, otherwise 'smoke')",
    )
    parser.add_argument(
        "--agent",
        choices=agent_runners.SUPPORTED_AGENTS,
        default="mini-swe-agent",
        help=(
            "Code Agent harness to evaluate in agent mode "
            f"(default: mini-swe-agent; options: {', '.join(agent_runners.SUPPORTED_AGENTS)})"
        ),
    )
    parser.add_argument(
        "--model",
        help=(
            "Model identifier: LiteLLM provider/model for mini-swe-agent, OpenAI model ID for codex, "
            "Gemini/Antigravity model slug for antigravity, or provider/model for opencode"
        ),
    )
    parser.add_argument(
        "--api-base",
        help=(
            "Optional upstream LLM API base URL for the host-side air-gapped reverse proxy "
            "(used by codex, antigravity, opencode)"
        ),
    )
    parser.add_argument(
        "--api-key-env",
        help=(
            "Optional host environment variable name holding the API key for the host-side reverse proxy "
            "(overrides default OPENAI_API_KEY / GEMINI_API_KEY / provider-specific key env)"
        ),
    )
    parser.add_argument(
        "--effort",
        help="Optional reasoning effort level for codex or antigravity (e.g. low, medium, high, xhigh)",
    )
    parser.add_argument(
        "--codex-wire-api",
        choices=("responses", "chat"),
        default="responses",
        help="Wire API protocol for Codex CLI custom provider proxy (default: responses)",
    )
    parser.add_argument(
        "--issue-granularity",
        choices=vm_eval.ISSUE_GRANULARITIES,
        default=vm_eval.DEFAULT_ISSUE_GRANULARITY,
        help=f"Issue description granularity to mount into each workspace (default: {vm_eval.DEFAULT_ISSUE_GRANULARITY})",
    )
    parser.add_argument(
        "--out",
        type=Path,
        required=True,
        help="New output directory for workspaces, trajectories, patches, and grade reports",
    )
    parser.add_argument(
        "--cache-dir",
        type=Path,
        default=ROOT / ".vm-cache",
        help="Persistent cache directory for release dependencies and base_commit tarballs (default: .vm-cache)",
    )
    parser.add_argument(
        "--docker-image",
        default=vm_eval.DEFAULT_DOCKER_IMAGE,
        help=f"Offline Debian 13 Docker image tag used for build/grading (default: {vm_eval.DEFAULT_DOCKER_IMAGE})",
    )
    parser.add_argument(
        "--agent-docker-image",
        default=vm_eval.DEFAULT_AGENTS_DOCKER_IMAGE,
        help=(
            "Overlay Docker image tag containing container CLI agents (codex, antigravity, opencode); "
            f"grading still uses --docker-image (default: {vm_eval.DEFAULT_AGENTS_DOCKER_IMAGE})"
        ),
    )
    parser.add_argument(
        "--no-build-image",
        action="store_true",
        help="Fail instead of automatically building missing Docker images",
    )
    parser.add_argument("--ca-file", type=Path, help="Optional CA certificate for docker build and LLM proxy")
    parser.add_argument("--memory-mib", type=int, default=3072)
    parser.add_argument(
        "--pids-limit",
        type=int,
        default=None,
        help="Optional container PIDs limit (defaults to 512 for mini-swe-agent, 1536 for container CLI agents)",
    )
    parser.add_argument("--step-limit", type=int, default=40)
    parser.add_argument("--wall-time-limit", type=int, default=1800)
    parser.add_argument("--command-timeout", type=int, default=600)
    parser.add_argument("--grade-timeout", type=int, default=1800)
    parser.add_argument(
        "--workers",
        type=int,
        default=1,
        help="Number of cases to run concurrently (default: 1; ignored in interactive mode)",
    )
    parser.add_argument(
        "--cleanup-workspace",
        action="store_true",
        help="Remove each case's workspace/ directory after grading (keeps patch, logs, trajectory, and grade.json)",
    )
    parser.add_argument(
        "--fail-fast",
        action="store_true",
        help="Stop immediately on the first failed case instead of running remaining cases",
    )
    parser.add_argument(
        "--resume",
        action="store_true",
        help="Reuse an existing --out directory, skipping cases that already passed and retrying incomplete/failed ones",
    )
    parser.add_argument(
        "--skip-completed",
        action="store_true",
        help="With --resume, skip any case that already finished grading cleanly (even if ok=false) and only run unfinished/errored cases",
    )
    return parser


def main(argv=None):
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.mode is None:
        args.mode = "agent" if args.model else "smoke"
    if args.mode == "agent" and not args.model:
        parser.error("--model is required when --mode agent")
    if args.mode != "agent" and args.agent != "mini-swe-agent":
        parser.error(f"--agent {args.agent} is only supported with --mode agent")
    if args.workers < 1:
        parser.error("--workers must be >= 1")
    effective_workers = 1 if args.mode == "interactive" else args.workers

    cases = resolve_case_list(args.suite, args.cases)
    out_root = args.out.resolve()
    if args.resume:
        out_root.mkdir(parents=True, exist_ok=True)
    else:
        out_root.mkdir(parents=True, exist_ok=False)

    image_id = ensure_docker_image(
        args.docker_image,
        auto_build=not args.no_build_image,
        ca_file=args.ca_file,
    )
    agent_image_id = None
    if args.mode == "agent" and args.agent in agent_runners.CONTAINER_CLI_AGENTS:
        agent_image_id = ensure_agents_docker_image(
            args.agent_docker_image,
            base_image=args.docker_image,
            auto_build=not args.no_build_image,
            ca_file=args.ca_file,
        )

    summary = {
        "started_at_utc": datetime.now(timezone.utc).isoformat(),
        "mode": args.mode,
        "agent": args.agent if args.mode in ("smoke", "agent") else None,
        "model": args.model,
        "step_limit": args.step_limit,
        "wall_time_limit": args.wall_time_limit,
        "issue_granularity": args.issue_granularity,
        "suite": args.suite if not args.cases else "custom",
        "workers": effective_workers,
        "docker_image": args.docker_image,
        "docker_image_id": image_id,
        "agent_docker_image": args.agent_docker_image if agent_image_id else None,
        "agent_docker_image_id": agent_image_id,
        "total_cases": len(cases),
        "completed": 0,
        "passed": 0,
        "failed": 0,
        "results": [],
    }
    write_json(out_root / "summary.json", summary)

    case_order = {cid: i for i, cid in enumerate(cases)}
    results_by_case = {}
    summary_lock = threading.Lock()
    stop_event = threading.Event()

    def _record_result(res):
        with summary_lock:
            results_by_case[res["case_id"]] = res
            ordered = [
                results_by_case[c]
                for c in sorted(results_by_case, key=lambda x: case_order[x])
            ]
            summary["results"] = ordered
            summary["completed"] = len(ordered)
            summary["passed"] = sum(1 for r in ordered if r.get("ok"))
            summary["failed"] = summary["completed"] - summary["passed"]
            summary["updated_at_utc"] = datetime.now(timezone.utc).isoformat()
            write_json(out_root / "summary.json", summary)

    pending = []
    for idx, cid in enumerate(cases, 1):
        case_out = out_root / cid
        res_file = case_out / "result.json"
        if args.resume and res_file.is_file():
            try:
                prev = json.loads(res_file.read_text(encoding="utf-8"))
            except (json.JSONDecodeError, OSError):
                prev = None
            model_matches = args.mode != "agent" or prev is None or prev.get("model") == args.model
            agent_matches = (
                args.mode != "agent"
                or prev is None
                or prev.get("agent", "mini-swe-agent") == args.agent
            )
            step_matches = (
                args.mode != "agent"
                or prev is None
                or prev.get("step_limit") in (None, args.step_limit)
            )
            already_done = isinstance(prev, dict) and (
                bool(prev.get("ok"))
                or (
                    args.skip_completed
                    and isinstance(prev.get("grade"), dict)
                    and not prev.get("error")
                )
            )
            if (
                already_done
                and prev.get("mode") == args.mode
                and model_matches
                and agent_matches
                and step_matches
                and prev.get("issue_granularity", vm_eval.DEFAULT_ISSUE_GRANULARITY)
                == args.issue_granularity
            ):
                label = "already passed" if prev.get("ok") else "already completed"
                print(
                    f"\n=== [{idx}/{len(cases)}] {cid} ({args.mode}/{args.agent}) [SKIPPED: {label}] ===",
                    flush=True,
                )
                _record_result(prev)
                continue
        if args.resume and case_out.exists():
            shutil.rmtree(case_out)
        pending.append((idx, cid))

    def _run_one(item):
        idx, cid = item
        if stop_event.is_set():
            return
        print(f"\n=== [{idx}/{len(cases)}] {cid} ({args.mode}/{args.agent}) ===", flush=True)
        try:
            res = run_single_case(
                cid,
                args,
                image_id,
                out_root,
                agent_image_id=agent_image_id,
            )
        except Exception as exc:
            res = {
                "case_id": cid,
                "mode": args.mode,
                "agent": args.agent if args.mode in ("smoke", "agent") else None,
                "ok": False,
                "error": f"{type(exc).__name__}: {exc}",
            }
            print(f"[{cid}] ERROR: {res['error']}", file=sys.stderr, flush=True)
        _record_result(res)
        status_label = "PASS" if res.get("ok") else "FAIL"
        print(
            f"[{cid}] {status_label} (elapsed={res.get('elapsed_sec', '?')}s)",
            flush=True,
        )
        if not res.get("ok") and args.fail_fast:
            stop_event.set()

    if effective_workers == 1:
        for item in pending:
            _run_one(item)
            if stop_event.is_set():
                break
    else:
        with concurrent.futures.ThreadPoolExecutor(max_workers=effective_workers) as pool:
            futs = [pool.submit(_run_one, item) for item in pending]
            for fut in concurrent.futures.as_completed(futs):
                fut.result()

    print(
        f"\nSummary ({args.mode}/{args.agent}): {summary['passed']}/{summary['total_cases']} passed -> {out_root / 'summary.json'}",
        flush=True,
    )
    return 0 if summary["passed"] == summary["total_cases"] else 1


if __name__ == "__main__":
    sys.exit(main())
