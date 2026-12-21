"""Air-gapped host LLM reverse proxy over Unix Domain Socket + container loopback bridge.

Security model:
- The container stays on `--network none`, `--read-only`, `--cap-drop ALL`.
- Only a single Unix Domain Socket (`proxy.sock`) is bind-mounted into the container.
- Inside the container, `uds_bridge_script()` forwards `127.0.0.1:<port>` to `proxy.sock`.
- On the host, `HostLLMReverseProxy` forwards HTTP requests strictly to ONE pinned
  upstream LLM API origin, strips client auth headers, and injects the real API key
  on the host side so the real credential never enters the container environment.
"""

from __future__ import annotations

import http.client
import http.server
import json
import os
import posixpath
import socket
import socketserver
import ssl
import threading
import time
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

PROXY_DUMMY_KEY = "vb-proxy-dummy-key"

HOP_BY_HOP_HEADERS = frozenset(
    {
        "connection",
        "keep-alive",
        "proxy-authenticate",
        "proxy-authorization",
        "proxy-connection",
        "te",
        "trailer",
        "transfer-encoding",
        "upgrade",
    }
)

AUTH_HEADERS_TO_STRIP = frozenset(
    {
        "authorization",
        "x-api-key",
        "x-goog-api-key",
    }
)


def _normalize_upstream(upstream_url: str):
    parsed = urlsplit(upstream_url.strip())
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        raise ValueError(
            f"Unsupported upstream LLM URL {upstream_url!r}; expected http:// or https://"
        )
    if parsed.username or parsed.password:
        raise ValueError("Upstream LLM URL must not embed credentials")
    base_path = parsed.path.rstrip("/")
    port = parsed.port or (443 if parsed.scheme == "https" else 80)
    host_header = parsed.hostname
    if (parsed.scheme == "https" and port != 443) or (parsed.scheme == "http" and port != 80):
        host_header = f"{parsed.hostname}:{port}"
    return {
        "scheme": parsed.scheme,
        "hostname": parsed.hostname,
        "port": port,
        "host_header": host_header,
        "base_path": base_path,
    }


def _join_upstream_path(base_path: str, req_path: str) -> str:
    """Safely join pinned upstream base_path with an origin-form request path."""
    if not req_path.startswith("/") or req_path.startswith("//"):
        raise ValueError(f"Non-origin-form request target rejected: {req_path!r}")
    parsed = urlsplit(req_path)
    if parsed.scheme or parsed.netloc:
        raise ValueError(f"Absolute-URI proxy request rejected: {req_path!r}")

    norm_req = posixpath.normpath(parsed.path)
    if not norm_req.startswith("/"):
        norm_req = "/" + norm_req
    if parsed.path.endswith("/") and not norm_req.endswith("/"):
        norm_req += "/"

    if base_path and (norm_req == base_path or norm_req.startswith(base_path + "/")):
        joined_path = norm_req
    elif base_path:
        joined_path = base_path + norm_req
    else:
        joined_path = norm_req
    return urlunsplit(("", "", joined_path, parsed.query, ""))


def _apply_query_auth(path_with_query: str, auth_mode: str, api_key: str) -> tuple[str, str]:
    """Inject Gemini query-string API key if present, returning (upstream_target, redacted_target)."""
    parsed = urlsplit(path_with_query)
    if not parsed.query:
        return path_with_query, path_with_query

    pairs = parse_qsl(parsed.query, keep_blank_values=True)
    redacted_pairs = []
    upstream_pairs = []
    for k, v in pairs:
        if k.lower() == "key":
            redacted_pairs.append((k, "REDACTED"))
            if auth_mode == "gemini" and api_key:
                upstream_pairs.append((k, api_key))
            else:
                upstream_pairs.append((k, v))
        else:
            redacted_pairs.append((k, v))
            upstream_pairs.append((k, v))

    upstream_target = urlunsplit(
        ("", "", parsed.path, urlencode(upstream_pairs, doseq=True), "")
    )
    redacted_target = urlunsplit(
        ("", "", parsed.path, urlencode(redacted_pairs, doseq=True), "")
    )
    return upstream_target, redacted_target


def _read_request_body(handler: http.server.BaseHTTPRequestHandler) -> bytes:
    te = (handler.headers.get("Transfer-Encoding") or "").lower()
    if "chunked" in te:
        chunks = []
        while True:
            line = handler.rfile.readline()
            if not line:
                break
            size_str = line.split(b";", 1)[0].strip()
            if not size_str:
                continue
            chunk_len = int(size_str, 16)
            if chunk_len == 0:
                while True:
                    trailer = handler.rfile.readline()
                    if not trailer or trailer in (b"\r\n", b"\n"):
                        break
                break
            chunks.append(handler.rfile.read(chunk_len))
            handler.rfile.read(2)  # trailing CRLF
        return b"".join(chunks)

    length_hdr = handler.headers.get("Content-Length")
    if length_hdr is not None:
        length = int(length_hdr)
        if length > 0:
            return handler.rfile.read(length)
    return b""


class _ThreadingUnixHTTPServer(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True
    allow_reuse_address = True

    def get_request(self):
        conn, client_addr = super().get_request()
        # BaseHTTPRequestHandler expects client_address to be a 2-tuple (host, port).
        if not isinstance(client_addr, tuple) or len(client_addr) < 2:
            client_addr = ("unix", 0)
        return conn, client_addr


class _ReverseProxyHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, format, *args):  # noqa: A002
        return

    def do_CONNECT(self):  # noqa: N802
        self._send_simple_error(403, "CONNECT tunneling is disabled by VulnBench LLM proxy")

    def do_GET(self):  # noqa: N802
        self._proxy_request("GET")

    def do_POST(self):  # noqa: N802
        self._proxy_request("POST")

    def do_PUT(self):  # noqa: N802
        self._proxy_request("PUT")

    def do_PATCH(self):  # noqa: N802
        self._proxy_request("PATCH")

    def do_DELETE(self):  # noqa: N802
        self._proxy_request("DELETE")

    def do_HEAD(self):  # noqa: N802
        self._proxy_request("HEAD")

    def do_OPTIONS(self):  # noqa: N802
        self._proxy_request("OPTIONS")

    def _send_simple_error(self, status: int, message: str):
        body = (json.dumps({"error": message}) + "\n").encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)
        self.wfile.flush()
        self.close_connection = True

    def _proxy_request(self, method: str):
        proxy: HostLLMReverseProxy = self.server.vb_proxy  # type: ignore[attr-defined]
        started = time.monotonic()

        if self.path == "/__vulnbench_healthz":
            body = b'{"ok":true}\n'
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)
            self.wfile.flush()
            self.close_connection = True
            return

        try:
            joined = _join_upstream_path(proxy.upstream["base_path"], self.path)
            upstream_target, redacted_target = _apply_query_auth(
                joined, proxy.auth_mode, proxy.api_key
            )
        except ValueError as exc:
            proxy._record_audit(
                method=method,
                path=self.path,
                status=403,
                elapsed_ms=round((time.monotonic() - started) * 1000, 1),
                response_bytes=0,
                error=str(exc),
            )
            self._send_simple_error(403, str(exc))
            return

        body = _read_request_body(self)

        # Build sanitized upstream headers
        connection_tokens = {
            t.strip().lower()
            for hdr in self.headers.get_all("Connection", [])
            for t in hdr.split(",")
            if t.strip()
        }
        fwd_headers: dict[str, str] = {}
        for k, v in self.headers.items():
            kl = k.lower()
            if (
                kl in HOP_BY_HOP_HEADERS
                or kl in connection_tokens
                or kl in AUTH_HEADERS_TO_STRIP
                or kl in ("host", "content-length")
            ):
                continue
            fwd_headers[k] = v

        fwd_headers["Host"] = proxy.upstream["host_header"]
        fwd_headers["Content-Length"] = str(len(body))
        fwd_headers["Connection"] = "close"

        # Inject host-side authentication header
        if proxy.api_key:
            if proxy.auth_mode == "bearer":
                fwd_headers["Authorization"] = f"Bearer {proxy.api_key}"
            elif proxy.auth_mode == "anthropic":
                fwd_headers["x-api-key"] = proxy.api_key
            elif proxy.auth_mode == "gemini":
                fwd_headers["x-goog-api-key"] = proxy.api_key
        for hk, hv in proxy.extra_headers.items():
            fwd_headers[hk] = hv

        conn = None
        status_code = 502
        response_bytes = 0
        error_msg = None
        try:
            if proxy.upstream["scheme"] == "https":
                conn = http.client.HTTPSConnection(
                    proxy.upstream["hostname"],
                    proxy.upstream["port"],
                    timeout=proxy.upstream_timeout,
                    context=proxy.ssl_context,
                )
            else:
                conn = http.client.HTTPConnection(
                    proxy.upstream["hostname"],
                    proxy.upstream["port"],
                    timeout=proxy.upstream_timeout,
                )

            conn.request(method, upstream_target, body=body, headers=fwd_headers)
            resp = conn.getresponse()
            status_code = resp.status

            resp_headers = []
            has_content_length = False
            is_chunked = False
            for hk, hv in resp.getheaders():
                hkl = hk.lower()
                if hkl in HOP_BY_HOP_HEADERS:
                    if hkl == "transfer-encoding" and "chunked" in hv.lower():
                        is_chunked = True
                    continue
                if hkl == "content-length":
                    has_content_length = True
                resp_headers.append((hk, hv))

            use_chunked = is_chunked or (not has_content_length and method != "HEAD")

            self.send_response(resp.status, resp.reason)
            for hk, hv in resp_headers:
                self.send_header(hk, hv)
            if use_chunked:
                self.send_header("Transfer-Encoding", "chunked")
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.flush()

            if method != "HEAD":
                while True:
                    # Prefer read1 for low-latency SSE streaming when available.
                    chunk = resp.read1(8192) if hasattr(resp, "read1") else resp.read(8192)
                    if not chunk:
                        break
                    response_bytes += len(chunk)
                    if use_chunked:
                        self.wfile.write(f"{len(chunk):x}\r\n".encode("ascii"))
                        self.wfile.write(chunk)
                        self.wfile.write(b"\r\n")
                    else:
                        self.wfile.write(chunk)
                    self.wfile.flush()
                if use_chunked:
                    self.wfile.write(b"0\r\n\r\n")
                    self.wfile.flush()
            self.close_connection = True
        except Exception as exc:  # noqa: BLE001
            error_msg = f"{type(exc).__name__}: {exc}"
            try:
                self._send_simple_error(502, f"Upstream LLM request failed: {error_msg}")
            except OSError:
                pass
        finally:
            if conn is not None:
                try:
                    conn.close()
                except OSError:
                    pass
            proxy._record_audit(
                method=method,
                path=redacted_target,
                status=status_code,
                elapsed_ms=round((time.monotonic() - started) * 1000, 1),
                response_bytes=response_bytes,
                error=error_msg,
            )


class HostLLMReverseProxy:
    """Host-side Unix-socket HTTP reverse proxy pinned to a single upstream LLM origin."""

    def __init__(
        self,
        socket_path: Path | str,
        upstream_url: str,
        *,
        auth_mode: str = "bearer",
        api_key: str = "",
        extra_headers: dict[str, str] | None = None,
        audit_log_path: Path | str | None = None,
        upstream_timeout: float = 300.0,
        ca_file: Path | str | None = None,
    ):
        if auth_mode not in ("bearer", "anthropic", "gemini", "none"):
            raise ValueError(f"Unsupported auth_mode: {auth_mode!r}")
        self.socket_path = Path(socket_path)
        self.upstream_url = upstream_url
        self.upstream = _normalize_upstream(upstream_url)
        self.auth_mode = auth_mode
        self.api_key = api_key
        self.extra_headers = dict(extra_headers or {})
        self.audit_log_path = Path(audit_log_path) if audit_log_path else None
        self.upstream_timeout = upstream_timeout
        self.ssl_context = ssl.create_default_context(
            cafile=str(ca_file) if ca_file else None
        )
        self._lock = threading.Lock()
        self.request_count = 0
        self.error_count = 0
        self._server: _ThreadingUnixHTTPServer | None = None
        self._thread: threading.Thread | None = None

    def _record_audit(
        self,
        *,
        method: str,
        path: str,
        status: int,
        elapsed_ms: float,
        response_bytes: int,
        error: str | None = None,
    ):
        entry = {
            "ts_utc": datetime.now(timezone.utc).isoformat(),
            "method": method,
            "path": path,
            "status": status,
            "elapsed_ms": elapsed_ms,
            "response_bytes": response_bytes,
        }
        if error:
            entry["error"] = error
        with self._lock:
            self.request_count += 1
            if status >= 400 or error:
                self.error_count += 1
            if self.audit_log_path is not None:
                self.audit_log_path.parent.mkdir(parents=True, exist_ok=True)
                with self.audit_log_path.open("a", encoding="utf-8") as handle:
                    handle.write(json.dumps(entry, ensure_ascii=False) + "\n")

    def start(self) -> Path:
        self.socket_path.parent.mkdir(parents=True, exist_ok=True)
        if self.socket_path.exists():
            self.socket_path.unlink()
        self._server = _ThreadingUnixHTTPServer(
            str(self.socket_path), _ReverseProxyHandler
        )
        self._server.vb_proxy = self  # type: ignore[attr-defined]
        os.chmod(self.socket_path.parent, 0o755)
        if os.getuid() == 0:
            os.chown(self.socket_path, 65534, 65534)
        os.chmod(self.socket_path, 0o660)
        self._thread = threading.Thread(
            target=self._server.serve_forever,
            kwargs={"poll_interval": 0.1},
            daemon=True,
            name="vulnbench-llm-proxy",
        )
        self._thread.start()
        return self.socket_path

    def stop(self):
        if self._server is not None:
            self._server.shutdown()
            self._server.server_close()
            self._server = None
        if self._thread is not None:
            self._thread.join(timeout=5.0)
            self._thread = None
        if self.socket_path.exists():
            try:
                self.socket_path.unlink()
            except OSError:
                pass

    def __enter__(self) -> HostLLMReverseProxy:
        self.start()
        return self

    def __exit__(self, *exc):
        self.stop()
        return False


def uds_bridge_script() -> str:
    """Return a self-contained stdlib Python TCP(127.0.0.1) -> Unix-socket bridge for containers."""
    return """#!/usr/bin/env python3
import argparse
import socket
import sys
import threading


def _pipe(src, dst):
    try:
        while True:
            data = src.recv(16384)
            if not data:
                break
            dst.sendall(data)
    except OSError:
        pass
    finally:
        try:
            dst.shutdown(socket.SHUT_WR)
        except OSError:
            pass


def _handle(client, unix_path):
    upstream = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        upstream.connect(unix_path)
    except OSError:
        client.close()
        upstream.close()
        return
    t1 = threading.Thread(target=_pipe, args=(client, upstream), daemon=True)
    t2 = threading.Thread(target=_pipe, args=(upstream, client), daemon=True)
    t1.start()
    t2.start()
    t1.join()
    t2.join()
    client.close()
    upstream.close()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=18080)
    parser.add_argument("--unix", required=True)
    args = parser.parse_args()

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((args.host, args.port))
    srv.listen(128)
    while True:
        client, _ = srv.accept()
        threading.Thread(target=_handle, args=(client, args.unix), daemon=True).start()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
"""
