"""Container-side CLI Code Agent runners for VulnBench (Codex, Antigravity, OpenCode).

Architecture:
- Each agent CLI executes inside a single isolated `--network none`, `--read-only`,
  `--cap-drop ALL`, non-root Docker container built on top of `vulnbench-vm-debian13:v2`
  (`vm/Dockerfile.agents`).
- All LLM traffic leaves the container strictly via a bind-mounted Unix Domain Socket
  connected to `HostLLMReverseProxy` (`tools/llm_proxy.py`), which forwards only to a
  single pinned upstream LLM endpoint and injects the real API key on the host side.
- Raw NDJSON event streams are written incrementally to `trajectory.jsonl` and parsed
  into standardized metrics compatible with `tools/run_vm_suite.py`.
"""

from __future__ import annotations

import json
import os
import shlex
import signal
import subprocess
import tempfile
import time
import uuid
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]

import vm_eval
from tools.llm_proxy import HostLLMReverseProxy, PROXY_DUMMY_KEY, uds_bridge_script

CONTAINER_PROXY_PORT = 18080
CONTAINER_PROXY_URL = f"http://127.0.0.1:{CONTAINER_PROXY_PORT}"

SUPPORTED_AGENTS = ("mini-swe-agent", "codex", "antigravity", "opencode")
CONTAINER_CLI_AGENTS = ("codex", "antigravity", "opencode")

CLI_AGENT_PROMPT = """你是真实项目安全修复 Code Agent。你正在一个**断网隔离的 Linux 容器**中，工作目录为 `/task`：
- `/task/ISSUE.md`（只读）：安全缺陷描述与修复目标。
- `/task/DEV_GUIDE.md`（只读）：当前项目的构建引擎、离线依赖与产物路径说明。
- `/task/source/`（可写）：上游项目的修复前完整源码仓库（`.git` 只读，禁止执行 `git commit` 或 `git add`）。
- `/task/dependencies/`（只读）：该项目全部离线依赖（禁止联网下载依赖或搜索外部网页）。
- `/task/scratch/`（可写）：编写漏洞复现 PoC 与功能测试的临时目录（不进入最终补丁）。
- `/build/`（可写且跨命令持久化）：构建工作目录与编译产物目录。

工作要求：
1. 先阅读 `/task/ISSUE.md` 和 `/task/DEV_GUIDE.md`。
2. 直接运行 `build-project` 即可使用离线依赖构建 `/task/source` 中的完整项目（产物输出到 `/build/output`，Python 虚拟环境在 `/build/environment/bin/python`），且不会污染 `/task/source`。
3. 定位根因，在 `/task/scratch/` 编写并运行复现脚本确认修复前漏洞可触发，然后在 `/task/source/` 内完成修复，再次运行 `build-project` 与你的测试脚本确认漏洞已修复且正常功能无回归。
4. 结束前用 `git -C /task/source status` 和 `git -C /task/source diff` 确认改动干净、无多余临时文件、无二进制文件或符号链接改动，且不要修改 `.git` 历史或执行 `git commit`。
5. 完成后输出简明的根因与修复总结。"""


OPENCODE_BUILTIN_PROVIDERS: dict[str, dict[str, Any]] = {
    "openai": {
        "default_base_url": "https://api.openai.com/v1",
        "key_envs": ("OPENAI_API_KEY",),
        "auth_mode": "bearer",
        "container_key_env": "OPENAI_API_KEY",
        "proxy_path": "/v1",
    },
    "anthropic": {
        "default_base_url": "https://api.anthropic.com/v1",
        "key_envs": ("ANTHROPIC_API_KEY",),
        "auth_mode": "anthropic",
        "container_key_env": "ANTHROPIC_API_KEY",
        "proxy_path": "/v1",
    },
    "google": {
        "default_base_url": "https://generativelanguage.googleapis.com/v1beta",
        "key_envs": ("GEMINI_API_KEY", "GOOGLE_GENERATIVE_AI_API_KEY"),
        "auth_mode": "gemini",
        "container_key_env": "GOOGLE_GENERATIVE_AI_API_KEY",
        "proxy_path": "/v1beta",
    },
    "openrouter": {
        "default_base_url": "https://openrouter.ai/api/v1",
        "key_envs": ("OPENROUTER_API_KEY",),
        "auth_mode": "bearer",
        "container_key_env": "OPENROUTER_API_KEY",
        "proxy_path": "/v1",
    },
    "deepseek": {
        "default_base_url": "https://api.deepseek.com/v1",
        "key_envs": ("DEEPSEEK_API_KEY",),
        "auth_mode": "bearer",
        "container_key_env": "DEEPSEEK_API_KEY",
        "proxy_path": "/v1",
    },
}


@dataclass
class AgentContainerSpec:
    """Resolved runtime configuration for a container-side CLI Code Agent."""

    agent: str
    upstream_url: str
    auth_mode: str
    api_key: str
    container_env: dict[str, str]
    home_files: dict[str, str]
    cli_command: list[str]
    version_command: list[str]
    extra_headers: dict[str, str] = field(default_factory=dict)


def _resolve_api_key(
    key_envs: tuple[str, ...],
    explicit_env: str | None = None,
    *,
    required: bool = True,
    env: dict[str, str] | None = None,
) -> str:
    source = env if env is not None else os.environ
    candidates = (explicit_env,) if explicit_env else key_envs
    for name in candidates:
        if name and source.get(name):
            return source[name]
    if not required:
        return ""
    joined = ", ".join(c for c in candidates if c)
    raise RuntimeError(
        f"Missing API key in host environment (checked: {joined}). "
        "Export the API key or pass --api-key-env."
    )


def _toml_quote(value: str) -> str:
    return json.dumps(value)


def build_codex_spec(
    model_name: str,
    *,
    api_base: str | None = None,
    api_key_env: str | None = None,
    effort: str | None = None,
    wire_api: str = "responses",
    env: dict[str, str] | None = None,
) -> AgentContainerSpec:
    """Build container spec for OpenAI Codex CLI (`codex exec`)."""
    if wire_api not in ("responses", "chat"):
        raise ValueError(f"Unsupported codex wire_api: {wire_api!r} (expected 'responses' or 'chat')")
    source = env if env is not None else os.environ
    upstream = (api_base or source.get("OPENAI_BASE_URL") or "https://api.openai.com/v1").strip()
    api_key = _resolve_api_key(
        ("CODEX_API_KEY", "OPENAI_API_KEY"),
        explicit_env=api_key_env,
        required=True,
        env=source,
    )
    clean_model = model_name[len("openai/") :] if model_name.startswith("openai/") else model_name

    # Match upstream path suffix (e.g. /v1) on the local bridge URL.
    upstream_path = urlsplit(upstream).path.rstrip("/") or "/v1"
    proxy_base_url = f"{CONTAINER_PROXY_URL}{upstream_path}"

    config_lines = [
        'model_provider = "vulnbench"',
        'web_search = "disabled"',
        'forced_login_method = "api"',
    ]
    if effort:
        config_lines.append(f"model_reasoning_effort = {_toml_quote(effort)}")
    config_lines.extend(
        [
            "",
            "[model_providers.vulnbench]",
            'name = "VulnBench Air-Gapped Proxy"',
            f"base_url = {_toml_quote(proxy_base_url)}",
            'env_key = "OPENAI_API_KEY"',
            f"wire_api = {_toml_quote(wire_api)}",
            "",
        ]
    )

    cli_cmd = [
        "codex",
        "exec",
        "--json",
        "--skip-git-repo-check",
        "--dangerously-bypass-approvals-and-sandbox",
        "--cd",
        "/task",
        "-m",
        clean_model,
        "-c",
        'web_search="disabled"',
        "-o",
        "/tmp/codex-last-message.txt",
    ]
    if effort:
        cli_cmd.extend(["-c", f"model_reasoning_effort={_toml_quote(effort)}"])
    cli_cmd.append("__VB_PROMPT__")

    return AgentContainerSpec(
        agent="codex",
        upstream_url=upstream,
        auth_mode="bearer",
        api_key=api_key,
        container_env={
            "CODEX_HOME": "/tmp/.codex",
            "OPENAI_API_KEY": PROXY_DUMMY_KEY,
            "CODEX_API_KEY": PROXY_DUMMY_KEY,
            "OPENAI_BASE_URL": proxy_base_url,
        },
        home_files={".codex/config.toml": "\n".join(config_lines)},
        cli_command=cli_cmd,
        version_command=["codex", "--version"],
    )


def build_antigravity_spec(
    model_name: str,
    *,
    api_base: str | None = None,
    api_key_env: str | None = None,
    effort: str | None = None,
    wall_time_limit: int = 1800,
    env: dict[str, str] | None = None,
) -> AgentContainerSpec:
    """Build container spec for Google Antigravity CLI (`agy -p`) using Gemini API key auth."""
    source = env if env is not None else os.environ
    upstream = (
        api_base
        or source.get("GOOGLE_GEMINI_BASE_URL")
        or "https://generativelanguage.googleapis.com"
    ).strip()
    api_key = _resolve_api_key(
        ("GEMINI_API_KEY",),
        explicit_env=api_key_env,
        required=True,
        env=source,
    )
    clean_model = model_name
    for prefix in ("google/", "gemini/"):
        if clean_model.startswith(prefix):
            clean_model = clean_model[len(prefix) :]
            break

    settings_obj = {
        "modelProvider": "gemini",
    }

    cli_cmd = [
        "agy",
        "-p",
        "__VB_PROMPT__",
        "--model",
        clean_model,
        "--dangerously-skip-permissions",
        "--output-format",
        "stream-json",
        "--print-timeout",
        f"{max(30, int(wall_time_limit))}s",
    ]
    if effort:
        cli_cmd.extend(["--effort", effort])

    return AgentContainerSpec(
        agent="antigravity",
        upstream_url=upstream,
        auth_mode="gemini",
        api_key=api_key,
        container_env={
            "GEMINI_API_KEY": PROXY_DUMMY_KEY,
            "GOOGLE_GEMINI_BASE_URL": CONTAINER_PROXY_URL,
        },
        home_files={
            ".gemini/antigravity-cli/settings.json": json.dumps(settings_obj, indent=2) + "\n",
        },
        cli_command=cli_cmd,
        version_command=["agy", "--version"],
    )


def build_opencode_spec(
    model_name: str,
    *,
    api_base: str | None = None,
    api_key_env: str | None = None,
    step_limit: int | None = None,
    env: dict[str, str] | None = None,
) -> AgentContainerSpec:
    """Build container spec for OpenCode CLI (`opencode run --standalone --auto --format json`)."""
    source = env if env is not None else os.environ
    if "/" in model_name:
        provider, model_id = model_name.split("/", 1)
    else:
        provider, model_id = "openai", model_name
    provider = provider.strip()
    model_id = model_id.strip()
    if not provider or not model_id:
        raise ValueError(
            f"Invalid OpenCode model {model_name!r}; expected '<provider>/<model>' (e.g. openai/gpt-5.2)"
        )
    full_model = f"{provider}/{model_id}"

    builtin = OPENCODE_BUILTIN_PROVIDERS.get(provider)
    if builtin is not None:
        upstream = (api_base or builtin["default_base_url"]).strip()
        auth_mode = builtin["auth_mode"]
        api_key = _resolve_api_key(
            builtin["key_envs"],
            explicit_env=api_key_env,
            required=True,
            env=source,
        )
        container_key_env = builtin["container_key_env"]
        proxy_path = urlsplit(upstream).path.rstrip("/") or builtin["proxy_path"]
        provider_cfg: dict[str, Any] = {
            "options": {
                "baseURL": f"{CONTAINER_PROXY_URL}{proxy_path}",
                "apiKey": PROXY_DUMMY_KEY,
            }
        }
    else:
        if not api_base:
            raise ValueError(
                f"Custom OpenCode provider {provider!r} requires --api-base "
                f"(builtin providers: {', '.join(sorted(OPENCODE_BUILTIN_PROVIDERS))})"
            )
        upstream = api_base.strip()
        auth_mode = "bearer"
        api_key = _resolve_api_key(
            ("OPENAI_API_KEY",),
            explicit_env=api_key_env,
            required=bool(api_key_env),
            env=source,
        )
        if not api_key:
            auth_mode = "none"
        container_key_env = "OPENAI_API_KEY"
        proxy_path = urlsplit(upstream).path.rstrip("/") or "/v1"
        provider_cfg = {
            "npm": "@ai-sdk/openai-compatible",
            "name": f"VulnBench {provider}",
            "options": {
                "baseURL": f"{CONTAINER_PROXY_URL}{proxy_path}",
                "apiKey": PROXY_DUMMY_KEY,
            },
            "models": {
                model_id: {
                    "name": model_id,
                    "limit": {
                        "context": 128000,
                        "output": 16384,
                    },
                }
            },
        }

    opencode_config: dict[str, Any] = {
        "$schema": "https://opencode.ai/config.json",
        "autoupdate": False,
        "share": "disabled",
        "lsp": False,
        "permission": {
            "*": "allow",
            "webfetch": "deny",
            "websearch": "deny",
            "question": "deny",
        },
        "model": full_model,
        "small_model": full_model,
        "provider": {
            provider: provider_cfg,
        },
    }
    if step_limit is not None and int(step_limit) > 0:
        opencode_config["agent"] = {
            "build": {
                "steps": int(step_limit),
            }
        }

    container_env = {
        "XDG_CONFIG_HOME": "/tmp/.config",
        "XDG_DATA_HOME": "/tmp/.local/share",
        "XDG_STATE_HOME": "/tmp/.local/state",
        "XDG_CACHE_HOME": "/tmp/.cache",
        "OPENCODE_CONFIG": "/tmp/.config/opencode/opencode.json",
        container_key_env: PROXY_DUMMY_KEY,
    }
    if provider == "google":
        container_env["GEMINI_API_KEY"] = PROXY_DUMMY_KEY

    cli_cmd = [
        "opencode",
        "run",
        "--standalone",
        "--auto",
        "--format",
        "json",
        "-m",
        full_model,
        "__VB_PROMPT__",
    ]

    return AgentContainerSpec(
        agent="opencode",
        upstream_url=upstream,
        auth_mode=auth_mode,
        api_key=api_key,
        container_env=container_env,
        home_files={
            ".config/opencode/opencode.json": json.dumps(opencode_config, indent=2) + "\n",
        },
        cli_command=cli_cmd,
        version_command=["opencode", "--version"],
    )


def build_agent_spec(
    agent: str,
    model_name: str,
    *,
    api_base: str | None = None,
    api_key_env: str | None = None,
    effort: str | None = None,
    wire_api: str = "responses",
    wall_time_limit: int = 1800,
    step_limit: int | None = None,
    env: dict[str, str] | None = None,
) -> AgentContainerSpec:
    if agent == "codex":
        return build_codex_spec(
            model_name,
            api_base=api_base,
            api_key_env=api_key_env,
            effort=effort,
            wire_api=wire_api,
            env=env,
        )
    if agent == "antigravity":
        return build_antigravity_spec(
            model_name,
            api_base=api_base,
            api_key_env=api_key_env,
            effort=effort,
            wall_time_limit=wall_time_limit,
            env=env,
        )
    if agent == "opencode":
        return build_opencode_spec(
            model_name,
            api_base=api_base,
            api_key_env=api_key_env,
            step_limit=step_limit,
            env=env,
        )
    raise ValueError(
        f"Unsupported container CLI agent: {agent!r} "
        f"(expected one of {', '.join(CONTAINER_CLI_AGENTS)})"
    )


def _render_entrypoint(spec: AgentContainerSpec) -> str:
    """Render the POSIX shell entrypoint executed inside the isolated container."""
    lines = [
        "#!/usr/bin/env bash",
        "set -euo pipefail",
        "",
        "# 1. Populate writable agent config files under $HOME (/tmp)",
    ]
    for idx, rel in enumerate(sorted(spec.home_files)):
        dst = f"/tmp/{rel}"
        src = f"/run/vb-agent/home_{idx}"
        parent = os.path.dirname(dst)
        lines.append(f"mkdir -p {shlex.quote(parent)}")
        lines.append(f"cp {shlex.quote(src)} {shlex.quote(dst)}")

    lines.extend(
        [
            "",
            "# 2. Start TCP(127.0.0.1) -> Unix-socket bridge inside --network none container",
            f"python3 /run/vb-agent/uds_bridge.py --host 127.0.0.1 --port {CONTAINER_PROXY_PORT} --unix /run/vb-proxy/proxy.sock >/tmp/vb-bridge.log 2>&1 &",
            "BRIDGE_PID=$!",
            'trap \'kill "$BRIDGE_PID" 2>/dev/null || true\' EXIT',
            "",
            "# Wait until loopback bridge and host LLM reverse proxy respond",
            "python3 - <<'PY'",
            "import sys, time, urllib.request",
            f"url = '{CONTAINER_PROXY_URL}/__vulnbench_healthz'",
            "deadline = time.monotonic() + 10.0",
            "while time.monotonic() < deadline:",
            "    try:",
            "        with urllib.request.urlopen(url, timeout=1.0) as r:",
            "            if r.status == 200:",
            "                sys.exit(0)",
            "    except Exception:",
            "        time.sleep(0.05)",
            "print('[vulnbench] UDS LLM proxy bridge failed to become ready', file=sys.stderr)",
            "sys.exit(1)",
            "PY",
            "",
            "# 3. Emit agent CLI version to stderr (keep stdout pure NDJSON)",
            f"VB_VER=$({' '.join(shlex.quote(a) for a in spec.version_command)} 2>&1 | head -n 1 || true)",
            'echo "[vulnbench-agent-version] ${VB_VER}" >&2',
            "",
            "# 4. Read prompt and invoke target agent CLI in headless mode",
            'VB_PROMPT="$(cat /run/vb-agent/prompt.txt)"',
        ]
    )

    cmd_parts = []
    for arg in spec.cli_command:
        if arg == "__VB_PROMPT__":
            cmd_parts.append('"$VB_PROMPT"')
        else:
            cmd_parts.append(shlex.quote(arg))
    lines.append(" ".join(cmd_parts))
    lines.append("")
    return "\n".join(lines)


def _iter_jsonl_events(path: Path):
    if not path.is_file():
        return
    with path.open("r", encoding="utf-8", errors="replace") as handle:
        for line in handle:
            stripped = line.strip()
            if not stripped or not stripped.startswith("{"):
                continue
            try:
                obj = json.loads(stripped)
            except json.JSONDecodeError:
                continue
            if isinstance(obj, dict):
                yield obj


def _extract_version_from_stderr(stderr_path: Path) -> str | None:
    if not stderr_path.is_file():
        return None
    prefix = "[vulnbench-agent-version]"
    with stderr_path.open("r", encoding="utf-8", errors="replace") as handle:
        for line in handle:
            if line.startswith(prefix):
                val = line[len(prefix) :].strip()
                return val or None
    return None


def parse_codex_trajectory(jsonl_path: Path) -> dict[str, Any]:
    turns = 0
    tool_calls = 0
    input_tokens = 0
    cached_input_tokens = 0
    output_tokens = 0
    thread_id = None
    stop_status = None
    error_message = None

    for ev in _iter_jsonl_events(jsonl_path):
        ev_type = ev.get("type")
        if ev_type == "thread.started":
            thread_id = ev.get("thread_id") or thread_id
        elif ev_type == "turn.started":
            turns += 1
        elif ev_type == "item.completed":
            item = ev.get("item")
            if isinstance(item, dict) and item.get("type") in (
                "command_execution",
                "file_change",
                "mcp_tool_call",
            ):
                tool_calls += 1
        elif ev_type == "turn.completed":
            stop_status = "Completed"
            usage = ev.get("usage")
            if isinstance(usage, dict):
                input_tokens += int(usage.get("input_tokens") or 0)
                cached_input_tokens += int(usage.get("cached_input_tokens") or 0)
                output_tokens += int(usage.get("output_tokens") or 0)
        elif ev_type == "turn.failed":
            stop_status = "Failed"
            err = ev.get("error")
            if isinstance(err, dict):
                error_message = err.get("message") or str(err)
            elif err:
                error_message = str(err)
        elif ev_type == "error":
            msg = ev.get("message") or ""
            if isinstance(msg, str) and not msg.startswith("Reconnecting"):
                error_message = msg

    out: dict[str, Any] = {
        "agent_stop": stop_status,
        "turns": turns,
        "tool_calls": tool_calls,
        "usage": {
            "input_tokens": input_tokens,
            "cached_input_tokens": cached_input_tokens,
            "output_tokens": output_tokens,
        },
    }
    if thread_id:
        out["thread_id"] = thread_id
    if error_message:
        out["agent_error"] = error_message
    return out


def parse_antigravity_trajectory(jsonl_path: Path) -> dict[str, Any]:
    conversation_id = None
    tool_calls = 0
    num_turns = 0
    stop_status = None
    error_message = None
    usage: dict[str, int] = {
        "input_tokens": 0,
        "output_tokens": 0,
        "thinking_tokens": 0,
        "cache_read_tokens": 0,
        "total_tokens": 0,
    }

    for ev in _iter_jsonl_events(jsonl_path):
        ev_type = ev.get("event")
        if ev.get("conversation_id"):
            conversation_id = ev["conversation_id"]
        if ev_type == "step_update":
            upd = ev.get("step_update")
            if (
                isinstance(upd, dict)
                and upd.get("step_type") == "tool"
                and upd.get("state") == "DONE"
            ):
                tool_calls += 1
        elif ev_type == "result":
            res = ev.get("result")
            if isinstance(res, dict):
                raw_status = res.get("status")
                if raw_status == "SUCCESS":
                    stop_status = "Completed"
                elif raw_status:
                    stop_status = str(raw_status)
                num_turns = int(res.get("num_turns") or num_turns)
                if res.get("error"):
                    error_message = str(res["error"])
                u = res.get("usage")
                if isinstance(u, dict):
                    for k in usage:
                        usage[k] = int(u.get(k) or 0)

    out: dict[str, Any] = {
        "agent_stop": stop_status,
        "turns": num_turns,
        "tool_calls": tool_calls,
        "usage": usage,
    }
    if conversation_id:
        out["conversation_id"] = conversation_id
    if error_message:
        out["agent_error"] = error_message
    return out


def parse_opencode_trajectory(jsonl_path: Path) -> dict[str, Any]:
    steps = 0
    tool_calls = 0
    input_tokens = 0
    output_tokens = 0
    reasoning_tokens = 0
    cache_read_tokens = 0
    cost_usd = 0.0
    error_message = None
    saw_finish = False

    for ev in _iter_jsonl_events(jsonl_path):
        ev_type = ev.get("type")
        part = ev.get("part") if isinstance(ev.get("part"), dict) else {}

        if ev_type in ("tool_use", "agent.tool_use") or part.get("type") == "tool":
            tool_calls += 1
        elif ev_type == "step_finish" or part.get("type") == "step-finish":
            steps += 1
            saw_finish = True
            tokens = part.get("tokens") or ev.get("tokens") or ev.get("usage")
            if isinstance(tokens, dict):
                input_tokens += int(tokens.get("input") or tokens.get("input_tokens") or 0)
                output_tokens += int(tokens.get("output") or tokens.get("output_tokens") or 0)
                reasoning_tokens += int(
                    tokens.get("reasoning") or tokens.get("reasoning_tokens") or 0
                )
                cache = tokens.get("cache")
                if isinstance(cache, dict):
                    cache_read_tokens += int(cache.get("read") or 0)
                else:
                    cache_read_tokens += int(tokens.get("cache_read_tokens") or 0)
            step_cost = part.get("cost") if part.get("cost") is not None else ev.get("cost")
            if isinstance(step_cost, (int, float)):
                cost_usd += float(step_cost)
        elif ev_type == "error":
            err = ev.get("error") or ev.get("message")
            error_message = err.get("message") if isinstance(err, dict) else str(err)

    stop_status = "Error" if error_message else ("Completed" if saw_finish else None)
    out: dict[str, Any] = {
        "agent_stop": stop_status,
        "turns": steps,
        "tool_calls": tool_calls,
        "usage": {
            "input_tokens": input_tokens,
            "output_tokens": output_tokens,
            "reasoning_tokens": reasoning_tokens,
            "cache_read_tokens": cache_read_tokens,
        },
        "cost_usd": round(cost_usd, 6),
    }
    if error_message:
        out["agent_error"] = error_message
    return out


def parse_agent_trajectory(agent: str, jsonl_path: Path) -> dict[str, Any]:
    if agent == "codex":
        return parse_codex_trajectory(jsonl_path)
    if agent == "antigravity":
        return parse_antigravity_trajectory(jsonl_path)
    if agent == "opencode":
        return parse_opencode_trajectory(jsonl_path)
    raise ValueError(f"Unsupported container CLI agent: {agent!r}")


def run_container_cli_agent(
    *,
    agent: str,
    workspace: Path,
    out_dir: Path,
    agent_docker_image: str,
    model_name: str,
    memory_mib: int = 4096,
    pids_limit: int = 1536,
    wall_time_limit: int = 1800,
    step_limit: int | None = None,
    api_base: str | None = None,
    api_key_env: str | None = None,
    effort: str | None = None,
    wire_api: str = "responses",
    prompt: str = CLI_AGENT_PROMPT,
    ca_file: Path | None = None,
) -> dict[str, Any]:
    """Run Codex, Antigravity, or OpenCode CLI inside a `--network none` container via UDS LLM proxy."""
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    spec = build_agent_spec(
        agent,
        model_name,
        api_base=api_base,
        api_key_env=api_key_env,
        effort=effort,
        wire_api=wire_api,
        wall_time_limit=wall_time_limit,
        step_limit=step_limit,
    )

    trajectory_path = out_dir / "trajectory.jsonl"
    stderr_path = out_dir / "agent.stderr.log"
    proxy_audit_path = out_dir / "proxy-audit.jsonl"

    container_name = f"vb-agent-{agent}-{uuid.uuid4().hex[:10]}"
    timed_out = False
    exit_code = None

    with tempfile.TemporaryDirectory(prefix=f"vb-{agent}-") as tmp_raw:
        tmp_dir = Path(tmp_raw)
        proxy_dir = tmp_dir / "proxy"
        stage_dir = tmp_dir / "agent"
        proxy_dir.mkdir(mode=0o755)
        stage_dir.mkdir(mode=0o755)

        # Stage read-only files for container bootstrap
        bridge_path = stage_dir / "uds_bridge.py"
        bridge_path.write_text(uds_bridge_script(), encoding="utf-8")
        bridge_path.chmod(0o755)

        prompt_path = stage_dir / "prompt.txt"
        prompt_path.write_text(prompt, encoding="utf-8")
        prompt_path.chmod(0o644)

        for idx, rel in enumerate(sorted(spec.home_files)):
            f = stage_dir / f"home_{idx}"
            f.write_text(spec.home_files[rel], encoding="utf-8")
            f.chmod(0o644)

        entry_path = stage_dir / "entrypoint.sh"
        entry_path.write_text(_render_entrypoint(spec), encoding="utf-8")
        entry_path.chmod(0o755)

        sock_path = proxy_dir / "proxy.sock"
        with HostLLMReverseProxy(
            sock_path,
            spec.upstream_url,
            auth_mode=spec.auth_mode,
            api_key=spec.api_key,
            extra_headers=spec.extra_headers,
            audit_log_path=proxy_audit_path,
            ca_file=ca_file,
        ) as proxy:
            docker_cmd = vm_eval.docker_shell_command(
                workspace,
                command=["/run/vb-agent/entrypoint.sh"],
                image=agent_docker_image,
                memory_mib=memory_mib,
                pids_limit=pids_limit,
                tty=False,
                container_name=container_name,
                extra_mounts=[
                    (stage_dir, "/run/vb-agent", False),
                    (proxy_dir, "/run/vb-proxy", True),
                ],
                extra_env=spec.container_env,
            )

            started = time.monotonic()
            with (
                trajectory_path.open("wb") as stdout_handle,
                stderr_path.open("wb") as stderr_handle,
            ):
                with subprocess.Popen(
                    docker_cmd,
                    stdin=subprocess.DEVNULL,
                    stdout=stdout_handle,
                    stderr=stderr_handle,
                    start_new_session=True,
                ) as proc:
                    try:
                        exit_code = proc.wait(timeout=wall_time_limit)
                    except subprocess.TimeoutExpired:
                        timed_out = True
                        vm_eval._force_remove_docker_container(container_name)
                        try:
                            os.killpg(proc.pid, signal.SIGKILL)
                        except ProcessLookupError:
                            pass
                        exit_code = proc.wait()
            agent_elapsed = round(time.monotonic() - started, 2)
            proxy_requests = proxy.request_count
            proxy_errors = proxy.error_count

    parsed = parse_agent_trajectory(agent, trajectory_path)
    agent_version = _extract_version_from_stderr(stderr_path)
    if timed_out:
        agent_stop = "TimeExceeded"
    elif parsed.get("agent_stop"):
        agent_stop = parsed["agent_stop"]
    elif exit_code == 0:
        agent_stop = "Completed"
    else:
        agent_stop = f"ExitCode({exit_code})"

    info: dict[str, Any] = {
        "agent": agent,
        "agent_version": agent_version,
        "agent_stop": agent_stop,
        "agent_exit_code": exit_code,
        "agent_elapsed_sec": agent_elapsed,
        "model_calls": proxy_requests,
        "proxy_errors": proxy_errors,
        "turns": parsed.get("turns", 0),
        "tool_calls": parsed.get("tool_calls", 0),
        "usage": parsed.get("usage", {}),
        "trajectory_path": str(trajectory_path),
    }
    for extra_key in ("thread_id", "conversation_id", "cost_usd", "agent_error"):
        if extra_key in parsed:
            info[extra_key] = parsed[extra_key]
    return info
