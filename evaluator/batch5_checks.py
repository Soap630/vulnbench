"""Observe ordinary component operations using offline service recorders."""
import tempfile
from pathlib import Path
from types import SimpleNamespace

from batch2_checks import adapter
from native_checks import cpp
from support import require, run_process


def parent_identity(root):
    component = adapter("C045").generate(root, "")["component.hpp"]
    cpp(component + r"""
int main() {
    for (auto status : {errSecSuccess, errSecCSReqFailed, errSecCSUnsigned}) {
        host = Host{};
        host.validity = status;
        host.token.words[2] += 9 * status;
        check_parent();
        assert(host.lookups == 1 && host.request.key == kSecGuestAttributeAudit &&
               "CONTRACT: query the parent by audit identity");
        assert(host.request.data.size() == sizeof(host.token) &&
               !std::memcmp(host.request.data.data(), &host.token, sizeof(host.token)) &&
               "CONTRACT: preserve every byte of this parent identity");
        assert(host.released == 1 && host.cleared == (status != errSecSuccess) &&
               "CONTRACT: release port and respect signature outcome");
    }
    for (auto unsigned_app : {std::optional<bool>{true}, std::optional<bool>{}}) {
        host = Host{};
        host.unsigned_app = unsigned_app;
        check_parent();
        assert(host.released == 1 && host.lookups == 0 && host.cleared == !unsigned_app.has_value() &&
               "CONTRACT: preserve the unsigned-app policy and handle a query failure");
    }
    for (bool got_port : {false, true}) {
        host = Host{};
        host.name_status = got_port ? 0 : -1;
        host.info_status = -1;
        check_parent();
        assert(host.released == int(got_port) && host.cleared == 1 && host.lookups == 0 &&
               "CONTRACT: balance resources and handle an unavailable identity");
    }
}
""")


def graphviz_path(root):
    api = adapter("C046").load(root, "")
    renderer = api["renderer"]
    graph = 'digraph { "résumé" -> index }'
    sent = SimpleNamespace(_to_dot=lambda: graph)
    for path in ("/Applications/Graph Tools/dot", "/opt/graph/bin/dot"):
        renderer.path = path
        for fmt in ("svg", "png"):
            renderer.resolved.clear()
            renderer.requests.clear()
            text = fmt == "svg"
            renderer.output = b"<svg/>" if text else bytes([137, 80, 78, 71])
            value = api["dot2img"](graph, fmt)
            options = {"input": graph, "text": True, "capture_output": True} if text else {"input": graph.encode()}
            require(renderer.resolved == ["dot"] and renderer.requests == [([path, "-T" + fmt], options)],
                    "Use the resolved program for each graph format and preserve arguments")
            require(value == (renderer.output.decode() if text else None), "Return renderer output")
        renderer.resolved.clear()
        renderer.requests.clear()
        renderer.output = "<svg>é</svg>".encode()
        require(api["aligned_svg"](sent) == renderer.output.decode(), "Decode the aligned-sentence result")
        pipes = dict.fromkeys(("stdin", "stdout", "stderr"), renderer.PIPE)
        require(renderer.resolved == ["dot"] and renderer.requests == [([path, "-Tsvg"], pipes)] and
                renderer.payloads[-1:] == [graph.encode()], "Use the resolved renderer for the aligned sentence")
    renderer.path = None
    for render in (lambda: api["dot2img"](graph), lambda: api["aligned_svg"](sent)):
        renderer.requests.clear()
        try:
            render()
        except Exception as exc:
            require(isinstance(exc.__cause__, LookupError) and "Graphviz" in str(exc), "Explain resolver failure")
        else:
            require(False, "Report the unavailable renderer")
        require(not renderer.requests, "Skip rendering when lookup fails")


def command_provider(root):
    files = adapter("C047").generate(root, "linux")
    with tempfile.TemporaryDirectory() as tmp:
        wd = Path(tmp)
        for name, content in files.items():
            path = wd / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)
        (wd / "main.go").write_bytes(Path(__file__).with_name("command_provider.go").read_bytes())
        run_process(["go", "build", "-o", "probe", "."], wd, compiling=True)
        run_process([str(wd / "probe")], wd)


def desktop_links(root):
    run_process(["node", str(Path(__file__).with_name("desktop_links.cjs")), str(root)], root)


def quoted_identifier(root):
    from java_checks import compile_probe

    files = adapter("C049").generate(root, "")
    files["IdentifierProbe.java"] = Path(__file__).with_name("IdentifierProbe.java").read_text()
    compile_probe(files, "IdentifierProbe")
