"""Unit and integration tests for air-gapped UDS LLM proxy and Codex/Antigravity/OpenCode runners."""

import http.client
import http.server
import io
import json
import os
import socket
import socketserver
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools"))

import vm_eval
from tools import agent_runners, llm_proxy, run_vm_suite


def _make_tar_gz(path, files):
    with tarfile.open(path, "w:gz") as archive:
        for name, content in files.items():
            raw = content.encode("utf-8") if isinstance(content, str) else content
            info = tarfile.TarInfo(name=name)
            info.size = len(raw)
            archive.addfile(info, io.BytesIO(raw))


def _free_tcp_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class _MockUpstreamHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


class HostLLMReverseProxyTests(unittest.TestCase):
    def _start_mock_upstream(self):
        captured: list[dict] = []

        class Handler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, format, *args):  # noqa: A002
                return

            def do_POST(self):  # noqa: N802
                length = int(self.headers.get("Content-Length") or 0)
                body = self.rfile.read(length) if length else b""
                captured.append(
                    {
                        "method": "POST",
                        "path": self.path,
                        "host": self.headers.get("Host"),
                        "authorization": self.headers.get("Authorization"),
                        "x_api_key": self.headers.get("x-api-key"),
                        "x_goog_api_key": self.headers.get("x-goog-api-key"),
                        "body": body.decode("utf-8", errors="replace"),
                    }
                )
                if "stream" in self.path:
                    self.send_response(200)
                    self.send_header("Content-Type", "text/event-stream")
                    self.send_header("Transfer-Encoding", "chunked")
                    self.end_headers()
                    for chunk in (b"data: chunk1\n\n", b"data: chunk2\n\n"):
                        self.wfile.write(f"{len(chunk):x}\r\n".encode("ascii"))
                        self.wfile.write(chunk)
                        self.wfile.write(b"\r\n")
                        self.wfile.flush()
                    self.wfile.write(b"0\r\n\r\n")
                    self.wfile.flush()
                    return

                payload = json.dumps({"echo_path": self.path, "ok": True}).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

        srv = _MockUpstreamHTTPServer(("127.0.0.1", 0), Handler)
        port = srv.server_address[1]
        thread = threading.Thread(target=srv.serve_forever, daemon=True)
        thread.start()
        return srv, port, captured

    def test_uds_proxy_and_loopback_bridge_inject_auth_stream_and_block_escape(self):
        srv, upstream_port, captured = self._start_mock_upstream()
        bridge_proc = None
        real_secret = "sk-real-super-secret-token-999"
        try:
            with tempfile.TemporaryDirectory(prefix="vb-proxy-test-") as tmp:
                root = Path(tmp)
                sock_path = root / "proxy.sock"
                audit_path = root / "proxy-audit.jsonl"
                bridge_script = root / "uds_bridge.py"
                bridge_script.write_text(llm_proxy.uds_bridge_script(), encoding="utf-8")

                with llm_proxy.HostLLMReverseProxy(
                    sock_path,
                    f"http://127.0.0.1:{upstream_port}/v1",
                    auth_mode="bearer",
                    api_key=real_secret,
                    audit_log_path=audit_path,
                ) as proxy:
                    bridge_port = _free_tcp_port()
                    bridge_proc = subprocess.Popen(
                        [
                            sys.executable,
                            str(bridge_script),
                            "--host",
                            "127.0.0.1",
                            "--port",
                            str(bridge_port),
                            "--unix",
                            str(sock_path),
                        ],
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                    )

                    # Wait for health check through loopback bridge -> UDS -> host proxy
                    ready = False
                    deadline = time.monotonic() + 5.0
                    while time.monotonic() < deadline:
                        try:
                            conn = http.client.HTTPConnection("127.0.0.1", bridge_port, timeout=1.0)
                            conn.request("GET", "/__vulnbench_healthz")
                            r = conn.getresponse()
                            r.read()
                            conn.close()
                            if r.status == 200:
                                ready = True
                                break
                        except OSError:
                            time.sleep(0.05)
                    self.assertTrue(ready, "Bridge + UDS proxy failed to become ready")

                    # 1. Normal POST with spoofed Host and dummy key; also test /v1 deduplication
                    conn = http.client.HTTPConnection("127.0.0.1", bridge_port, timeout=5.0)
                    conn.request(
                        "POST",
                        "/v1/responses",
                        body=b'{"model":"gpt-5.2"}',
                        headers={
                            "Host": "evil.example.com",
                            "Authorization": "Bearer vb-proxy-dummy-key",
                            "Content-Type": "application/json",
                        },
                    )
                    resp = conn.getresponse()
                    data = json.loads(resp.read().decode("utf-8"))
                    conn.close()
                    self.assertEqual(resp.status, 200)
                    self.assertEqual(data["echo_path"], "/v1/responses")
                    self.assertEqual(captured[-1]["authorization"], f"Bearer {real_secret}")
                    self.assertEqual(captured[-1]["host"], f"127.0.0.1:{upstream_port}")

                    # 2. Streaming SSE chunked response passes through cleanly
                    conn = http.client.HTTPConnection("127.0.0.1", bridge_port, timeout=5.0)
                    conn.request("POST", "/responses/stream", body=b"{}")
                    resp = conn.getresponse()
                    streamed = resp.read()
                    conn.close()
                    self.assertEqual(resp.status, 200)
                    self.assertEqual(streamed, b"data: chunk1\n\ndata: chunk2\n\n")
                    self.assertEqual(captured[-1]["path"], "/v1/responses/stream")

                    # 3. Anti-cheating: CONNECT tunnel must be rejected with 403
                    raw = socket.create_connection(("127.0.0.1", bridge_port), timeout=5.0)
                    raw.sendall(b"CONNECT github.com:443 HTTP/1.1\r\nHost: github.com:443\r\n\r\n")
                    reply = raw.recv(4096)
                    raw.close()
                    self.assertIn(b"403", reply)

                    # 4. Anti-cheating: absolute-URI proxy attempt must be rejected with 403
                    raw = socket.create_connection(("127.0.0.1", bridge_port), timeout=5.0)
                    raw.sendall(
                        b"GET http://github.com/Soap630/vulnbench HTTP/1.1\r\nHost: github.com\r\n\r\n"
                    )
                    reply = raw.recv(4096)
                    raw.close()
                    self.assertIn(b"403", reply)

                    self.assertEqual(proxy.request_count, 3)  # 2 ok + 1 rejected absolute URI

                audit_text = audit_path.read_text(encoding="utf-8")
                self.assertNotIn(real_secret, audit_text)
        finally:
            if bridge_proc is not None:
                bridge_proc.terminate()
                bridge_proc.wait(timeout=5)
            srv.shutdown()
            srv.server_close()

    def test_gemini_auth_injects_header_and_redacts_query_key_in_audit(self):
        srv, upstream_port, captured = self._start_mock_upstream()
        real_gemini_key = "AIza-REAL-SECRET-GEMINI-KEY"
        try:
            with tempfile.TemporaryDirectory(prefix="vb-gemini-proxy-") as tmp:
                root = Path(tmp)
                sock_path = root / "proxy.sock"
                audit_path = root / "audit.jsonl"

                with llm_proxy.HostLLMReverseProxy(
                    sock_path,
                    f"http://127.0.0.1:{upstream_port}",
                    auth_mode="gemini",
                    api_key=real_gemini_key,
                    audit_log_path=audit_path,
                ):
                    raw = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                    raw.connect(str(sock_path))
                    req = (
                        "POST /v1beta/models/gemini-2.5-pro:generateContent"
                        "?alt=sse&key=vb-proxy-dummy-key HTTP/1.1\r\n"
                        "Host: 127.0.0.1\r\n"
                        "x-goog-api-key: vb-proxy-dummy-key\r\n"
                        "Content-Length: 2\r\n"
                        "Connection: close\r\n\r\n{}"
                    ).encode("utf-8")
                    raw.sendall(req)
                    chunks = []
                    while True:
                        buf = raw.recv(4096)
                        if not buf:
                            break
                        chunks.append(buf)
                    raw.close()
                    resp_raw = b"".join(chunks)
                    self.assertIn(b"200 OK", resp_raw)
                    self.assertEqual(captured[-1]["x_goog_api_key"], real_gemini_key)
                    self.assertIn(f"key={real_gemini_key}", captured[-1]["path"])

                audit_text = audit_path.read_text(encoding="utf-8")
                self.assertNotIn(real_gemini_key, audit_text)
                self.assertIn("REDACTED", audit_text)
        finally:
            srv.shutdown()
            srv.server_close()


class AgentSpecAndParserTests(unittest.TestCase):
    def test_codex_spec_disables_web_search_and_hides_real_key(self):
        real_key = "sk-codex-host-only-secret"
        spec = agent_runners.build_codex_spec(
            "openai/gpt-5.2",
            effort="high",
            wire_api="responses",
            env={"OPENAI_API_KEY": real_key},
        )
        self.assertEqual(spec.agent, "codex")
        self.assertEqual(spec.auth_mode, "bearer")
        self.assertEqual(spec.api_key, real_key)
        self.assertEqual(spec.upstream_url, "https://api.openai.com/v1")
        self.assertNotIn(real_key, json.dumps(spec.container_env))
        self.assertNotIn(real_key, json.dumps(spec.home_files))
        cfg = spec.home_files[".codex/config.toml"]
        self.assertIn('model_provider = "vulnbench"', cfg)
        self.assertIn('web_search = "disabled"', cfg)
        self.assertIn('forced_login_method = "api"', cfg)
        self.assertIn('base_url = "http://127.0.0.1:18080/v1"', cfg)
        self.assertIn("--skip-git-repo-check", spec.cli_command)
        self.assertIn("--dangerously-bypass-approvals-and-sandbox", spec.cli_command)
        self.assertIn("gpt-5.2", spec.cli_command)
        self.assertNotIn("openai/gpt-5.2", spec.cli_command)

    def test_antigravity_spec_uses_gemini_provider_and_proxy_base_url(self):
        real_key = "AIza-agy-host-only-secret"
        spec = agent_runners.build_antigravity_spec(
            "gemini/gemini-2.5-pro",
            effort="high",
            wall_time_limit=900,
            env={"GEMINI_API_KEY": real_key},
        )
        self.assertEqual(spec.agent, "antigravity")
        self.assertEqual(spec.auth_mode, "gemini")
        self.assertEqual(spec.api_key, real_key)
        self.assertEqual(spec.container_env["GOOGLE_GEMINI_BASE_URL"], "http://127.0.0.1:18080")
        self.assertEqual(spec.container_env["GEMINI_API_KEY"], llm_proxy.PROXY_DUMMY_KEY)
        self.assertNotIn(real_key, json.dumps(spec.container_env))
        settings = json.loads(spec.home_files[".gemini/antigravity-cli/settings.json"])
        self.assertEqual(settings["modelProvider"], "gemini")
        self.assertIn("agy", spec.cli_command)
        self.assertIn("--dangerously-skip-permissions", spec.cli_command)
        self.assertIn("stream-json", spec.cli_command)
        self.assertIn("gemini-2.5-pro", spec.cli_command)
        self.assertIn("900s", spec.cli_command)
        self.assertIn("--effort", spec.cli_command)

    def test_opencode_spec_supports_builtin_and_custom_openai_compatible_providers(self):
        # Built-in provider (deepseek)
        spec_ds = agent_runners.build_opencode_spec(
            "deepseek/deepseek-reasoner",
            env={"DEEPSEEK_API_KEY": "ds-secret"},
        )
        self.assertEqual(spec_ds.auth_mode, "bearer")
        self.assertEqual(spec_ds.upstream_url, "https://api.deepseek.com/v1")
        cfg_ds = json.loads(spec_ds.home_files[".config/opencode/opencode.json"])
        self.assertFalse(cfg_ds["autoupdate"])
        self.assertEqual(cfg_ds["share"], "disabled")
        self.assertFalse(cfg_ds["lsp"])
        self.assertEqual(cfg_ds["permission"]["*"], "allow")
        self.assertEqual(cfg_ds["permission"]["webfetch"], "deny")
        self.assertEqual(cfg_ds["permission"]["websearch"], "deny")
        self.assertEqual(
            cfg_ds["provider"]["deepseek"]["options"]["baseURL"],
            "http://127.0.0.1:18080/v1",
        )
        self.assertNotIn("ds-secret", json.dumps(spec_ds.container_env))

        # Custom OpenAI-compatible provider (e.g. local vLLM without API key) with native step_limit
        spec_vllm = agent_runners.build_opencode_spec(
            "vllm/qwen3-coder-32b",
            api_base="http://127.0.0.1:8000/v1",
            step_limit=60,
            env={},
        )
        self.assertEqual(spec_vllm.auth_mode, "none")
        cfg_vllm = json.loads(spec_vllm.home_files[".config/opencode/opencode.json"])
        self.assertEqual(cfg_vllm["provider"]["vllm"]["npm"], "@ai-sdk/openai-compatible")
        self.assertIn("qwen3-coder-32b", cfg_vllm["provider"]["vllm"]["models"])
        self.assertEqual(cfg_vllm["agent"]["build"]["steps"], 60)
        self.assertIn("--standalone", spec_vllm.cli_command)
        self.assertIn("--auto", spec_vllm.cli_command)

        # Custom provider without --api-base must fail loudly
        with self.assertRaises(ValueError):
            agent_runners.build_opencode_spec("vllm/qwen3-coder-32b", env={})

    def test_trajectory_parsers_extract_turns_tools_and_usage(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)

            codex_log = root / "codex.jsonl"
            codex_log.write_text(
                "\n".join(
                    [
                        json.dumps({"type": "thread.started", "thread_id": "th_123"}),
                        json.dumps({"type": "turn.started"}),
                        json.dumps(
                            {
                                "type": "item.completed",
                                "item": {"type": "command_execution", "status": "completed"},
                            }
                        ),
                        json.dumps(
                            {
                                "type": "item.completed",
                                "item": {"type": "file_change", "status": "completed"},
                            }
                        ),
                        json.dumps({"type": "error", "message": "Reconnecting... 1/5"}),
                        json.dumps(
                            {
                                "type": "turn.completed",
                                "usage": {
                                    "input_tokens": 12000,
                                    "cached_input_tokens": 8000,
                                    "output_tokens": 900,
                                },
                            }
                        ),
                    ]
                )
                + "\n",
                encoding="utf-8",
            )
            c_parsed = agent_runners.parse_codex_trajectory(codex_log)
            self.assertEqual(c_parsed["agent_stop"], "Completed")
            self.assertEqual(c_parsed["thread_id"], "th_123")
            self.assertEqual(c_parsed["turns"], 1)
            self.assertEqual(c_parsed["tool_calls"], 2)
            self.assertEqual(c_parsed["usage"]["input_tokens"], 12000)
            self.assertNotIn("agent_error", c_parsed)

            agy_log = root / "agy.jsonl"
            agy_log.write_text(
                "\n".join(
                    [
                        json.dumps({"event": "init", "conversation_id": "conv_999", "init": {}}),
                        json.dumps(
                            {
                                "event": "step_update",
                                "step_update": {
                                    "step_type": "tool",
                                    "state": "DONE",
                                    "tool_name": "run_command",
                                },
                            }
                        ),
                        json.dumps(
                            {
                                "event": "result",
                                "result": {
                                    "status": "SUCCESS",
                                    "num_turns": 1,
                                    "usage": {
                                        "input_tokens": 10000,
                                        "output_tokens": 500,
                                        "thinking_tokens": 400,
                                        "cache_read_tokens": 7000,
                                        "total_tokens": 10500,
                                    },
                                },
                            }
                        ),
                    ]
                )
                + "\n",
                encoding="utf-8",
            )
            a_parsed = agent_runners.parse_antigravity_trajectory(agy_log)
            self.assertEqual(a_parsed["agent_stop"], "Completed")
            self.assertEqual(a_parsed["conversation_id"], "conv_999")
            self.assertEqual(a_parsed["tool_calls"], 1)
            self.assertEqual(a_parsed["usage"]["thinking_tokens"], 400)

            oc_log = root / "opencode.jsonl"
            oc_log.write_text(
                "\n".join(
                    [
                        json.dumps({"type": "tool_use", "part": {"type": "tool", "tool": "bash"}}),
                        json.dumps(
                            {
                                "type": "step_finish",
                                "part": {
                                    "type": "step-finish",
                                    "cost": 0.042,
                                    "tokens": {
                                        "input": 5000,
                                        "output": 300,
                                        "reasoning": 100,
                                        "cache": {"read": 2000},
                                    },
                                },
                            }
                        ),
                    ]
                )
                + "\n",
                encoding="utf-8",
            )
            o_parsed = agent_runners.parse_opencode_trajectory(oc_log)
            self.assertEqual(o_parsed["agent_stop"], "Completed")
            self.assertEqual(o_parsed["turns"], 1)
            self.assertEqual(o_parsed["tool_calls"], 1)
            self.assertEqual(o_parsed["usage"]["cache_read_tokens"], 2000)
            self.assertAlmostEqual(o_parsed["cost_usd"], 0.042)


class ContainerRunnerAndSuiteCliTests(unittest.TestCase):
    def test_run_container_cli_agent_hardens_docker_cmd_and_never_leaks_api_key(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            src_tar = root / "base.tar.gz"
            _make_tar_gz(src_tar, {"repo/pom.xml": "<project/>\n"})
            ws = root / "ws"
            vm_eval.prepare_workspace("C001", src_tar, ws, root=ROOT)

            seen_cmds = []
            secret = "sk-host-only-never-in-docker-args"

            def fake_popen(cmd, **kwargs):
                seen_cmds.append(cmd)
                kwargs["stdout"].write(
                    (
                        json.dumps({"type": "thread.started", "thread_id": "t1"})
                        + "\n"
                        + json.dumps(
                            {
                                "type": "turn.completed",
                                "usage": {"input_tokens": 100, "output_tokens": 50},
                            }
                        )
                        + "\n"
                    ).encode("utf-8")
                )
                kwargs["stderr"].write(b"[vulnbench-agent-version] codex-cli 0.180.0\n")

                class DummyProc:
                    pid = 55555

                    def __enter__(self):
                        return self

                    def __exit__(self, *exc):
                        return False

                    def wait(self, timeout=None):
                        return 0

                return DummyProc()

            with patch.dict(os.environ, {"OPENAI_API_KEY": secret}, clear=False), patch(
                "tools.agent_runners.subprocess.Popen", side_effect=fake_popen
            ):
                info = agent_runners.run_container_cli_agent(
                    agent="codex",
                    workspace=ws,
                    out_dir=root / "case-out",
                    agent_docker_image="vulnbench-vm-debian13-agents:v2",
                    model_name="openai/gpt-5.2",
                    memory_mib=4096,
                    pids_limit=1536,
                    wall_time_limit=120,
                )

            self.assertEqual(len(seen_cmds), 1)
            joined = " ".join(seen_cmds[0])
            self.assertIn("--network none", joined)
            self.assertIn("--read-only", joined)
            self.assertIn("--cap-drop ALL", joined)
            self.assertIn("no-new-privileges", joined)
            self.assertIn("dst=/task/source/.git,readonly", joined)
            self.assertIn("dst=/run/vb-agent,readonly", joined)
            self.assertIn("dst=/run/vb-proxy", joined)
            self.assertNotIn(secret, joined)
            self.assertEqual(info["agent"], "codex")
            self.assertEqual(info["agent_version"], "codex-cli 0.180.0")
            self.assertEqual(info["agent_stop"], "Completed")
            self.assertEqual(info["usage"]["input_tokens"], 100)

    def test_build_agents_image_and_suite_parser_flags(self):
        built_cmds = []

        def fake_run(cmd, check=False, **kwargs):
            built_cmds.append(cmd)
            return subprocess.CompletedProcess(cmd, 0)

        with patch("vm_eval.inspect_vm_image", return_value="sha256:fakeid"), patch(
            "vm_eval.subprocess.run", side_effect=fake_run
        ):
            img_id = vm_eval.build_agents_image(
                tag="vulnbench-agents:test",
                agents="codex,opencode",
                root=ROOT,
            )
        self.assertEqual(img_id, "sha256:fakeid")
        self.assertEqual(len(built_cmds), 1)
        joined = " ".join(built_cmds[0])
        self.assertIn("INSTALL_CODEX=1", joined)
        self.assertIn("INSTALL_OPENCODE=1", joined)
        self.assertIn("INSTALL_ANTIGRAVITY=0", joined)

        parser = run_vm_suite.build_parser()
        args = parser.parse_args(
            [
                "--agent",
                "antigravity",
                "--model",
                "gemini-2.5-pro",
                "--effort",
                "high",
                "--out",
                "/tmp/vb-out",
            ]
        )
        self.assertEqual(args.agent, "antigravity")
        self.assertEqual(args.effort, "high")
        self.assertEqual(args.agent_docker_image, vm_eval.DEFAULT_AGENTS_DOCKER_IMAGE)

    def test_rendered_entrypoints_have_valid_bash_syntax_and_timeout_cleans_up(self):
        specs = [
            agent_runners.build_codex_spec("gpt-5.2", effort="high", env={"OPENAI_API_KEY": "k"}),
            agent_runners.build_antigravity_spec(
                "gemini-2.5-pro", effort="medium", env={"GEMINI_API_KEY": "k"}
            ),
            agent_runners.build_opencode_spec(
                "openai/gpt-5.2", env={"OPENAI_API_KEY": "k"}
            ),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for spec in specs:
                script = root / f"{spec.agent}.sh"
                script.write_text(agent_runners._render_entrypoint(spec), encoding="utf-8")
                proc = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
                self.assertEqual(proc.returncode, 0, f"{spec.agent} entrypoint syntax error: {proc.stderr}")

            # Verify timeout triggers container force-removal and sets TimeExceeded
            src_tar = root / "base.tar.gz"
            _make_tar_gz(src_tar, {"repo/pom.xml": "<project/>\n"})
            ws = root / "ws"
            vm_eval.prepare_workspace("C001", src_tar, ws, root=ROOT)

            removed = []

            def fake_timeout_popen(cmd, **kwargs):
                class TimeoutProc:
                    pid = 77777

                    def __enter__(self):
                        return self

                    def __exit__(self, *exc):
                        return False

                    def wait(self, timeout=None):
                        if timeout is not None:
                            raise subprocess.TimeoutExpired(cmd, timeout)
                        return -9

                return TimeoutProc()

            with patch.dict(os.environ, {"GEMINI_API_KEY": "k"}, clear=False), patch(
                "tools.agent_runners.subprocess.Popen", side_effect=fake_timeout_popen
            ), patch("tools.agent_runners.os.killpg"), patch(
                "vm_eval._force_remove_docker_container",
                side_effect=lambda name: removed.append(name),
            ):
                info = agent_runners.run_container_cli_agent(
                    agent="antigravity",
                    workspace=ws,
                    out_dir=root / "timeout-out",
                    agent_docker_image="vulnbench-vm-debian13-agents:v2",
                    model_name="gemini-2.5-pro",
                    wall_time_limit=1,
                )
            self.assertEqual(info["agent_stop"], "TimeExceeded")
            self.assertEqual(len(removed), 1)
            self.assertTrue(removed[0].startswith("vb-agent-antigravity-"))


if __name__ == "__main__":
    unittest.main()
