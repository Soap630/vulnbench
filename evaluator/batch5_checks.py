"""Observe ordinary component operations using offline service recorders."""
import tempfile
from pathlib import Path
from observations import observe

from native_checks import cpp
from support import adapter, require, run_process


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
    graph = 'digraph { "résumé" -> index }'
    for path in ("/Applications/Graph Tools/dot", "/opt/graph/bin/dot", None):
        for fmt in ("svg", "png", "aligned"):
            outcome, resolved, requests, payloads = observe(root, "graphviz_path", path, fmt, graph)
            require(resolved == ["dot"], "Resolve the renderer")
            if path is None:
                require(outcome[0] == "error" and "graphviz" in outcome[1].lower() and not requests,
                        "Explain the missing renderer before launch")
                continue
            if fmt == "aligned":
                options = dict.fromkeys(("stdin", "stdout", "stderr"), "PIPE")
                require(payloads == [graph.encode().hex()], "Send the aligned graph")
            else:
                options = (dict(input=graph, text=True, capture_output=True) if fmt == "svg"
                           else dict(input=graph.encode().hex()))
            require(requests == [[[path, "-T" + ("svg" if fmt == "aligned" else fmt)], options]],
                    "Use the resolved program and preserve arguments")
            require(outcome == ["returned", None if fmt == "png" else "<svg>é</svg>"], "Return renderer output")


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
