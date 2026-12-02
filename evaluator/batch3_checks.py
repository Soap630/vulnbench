"""Offline checks for platform selection and shipped build declarations."""

import json
import re
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

from support import adapter, require, run_process


def path_separators(root):
    probe = r'''
include!("component.rs");
fn main() {
    let cygwin = cfg!(fixture_os = "cygwin");
    for b in 0..=255 {
        let expected = b == b'/' || (cygwin && b == b'\\');
        assert_eq!(is_sep_byte(b), expected, "CONTRACT: ordinary separator");
        assert_eq!(is_verbatim_sep(b), expected, "CONTRACT: verbatim separator");
    }
    assert_eq!(MAIN_SEP, '/', "CONTRACT: preferred character");
    assert_eq!(MAIN_SEP_STR, "/", "CONTRACT: preferred string");
    std::fs::write(std::env::var("VULNBENCH_RESULT").unwrap(), "complete").unwrap();
}
'''
    for platform in ("linux", "cygwin"):
        with tempfile.TemporaryDirectory() as tmp:
            wd = Path(tmp)
            for name, data in adapter("C035").generate(root, platform).items():
                target = wd / name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(data)
            (wd / "probe.rs").write_text(probe)
            run_process(["rustc", "--edition=2021", "--cfg", f'fixture_os="{platform}"',
                         "probe.rs"], wd, compiling=True)
            run_process([str(wd / "probe")], wd)


def local_capability(root):
    path = root / "src-tauri/capabilities/default.json"
    cap = json.loads(path.read_text())
    require(cap.get("identifier") == "pake-capability", "Preserve the capability identifier")
    require(cap.get("local", True) is True and "remote" not in cap,
            "The default capability must apply to local content only")
    require(set(cap.get("webviews", [])) == {"pake", "pake-*"} and not cap.get("windows"),
            "Preserve the webview selection")
    require("platforms" not in cap or set(cap["platforms"]) >= {"linux", "macOS", "windows"},
            "Keep the capability available on all three desktop platforms")
    permissions = {
        "allow-download-file", "allow-send-notification", "allow-increment-dock-badge",
        "allow-set-dock-badge", "allow-set-dock-badge-label", "allow-clear-dock-badge",
        "allow-update-theme-mode", "allow-set-zoom", "allow-webview-navigate",
        "shell:allow-open", "core:window:allow-theme", "core:window:allow-start-dragging",
        "core:window:allow-toggle-maximize", "core:window:allow-is-fullscreen",
        "core:window:allow-set-fullscreen", "core:window:allow-set-resizable",
        "core:window:allow-maximize", "core:window:allow-minimize", "core:window:allow-close",
        "core:webview:allow-internal-toggle-devtools", "notification:allow-is-permission-granted",
        "notification:allow-notify", "notification:allow-get-active",
        "notification:allow-register-listener", "notification:allow-register-action-types",
        "notification:default", "core:path:default",
    }
    entries = cap.get("permissions", [])
    require(isinstance(entries, list) and all(isinstance(p, str) for p in entries)
            and set(entries) == permissions, "Keep the required local permissions")


def sandbox_dependency(root):
    document = ET.parse(root / "pom.xml").getroot()
    ns = {"p": "http://maven.apache.org/POM/4.0.0"}

    def value(element, field, default=""):
        text = element.findtext("p:" + field, default, ns).strip()
        prop = re.fullmatch(r"\$\{([\w.-]+)\}", text)
        if prop:
            return document.findtext("p:properties/p:" + prop[1], "", ns).strip()
        return text

    require(value(document, "packaging") == "hpi", "Keep plugin packaging")
    deps = [dep for dep in document.findall("p:dependencies/p:dependency", ns)
            if value(dep, "groupId") == "org.kohsuke" and value(dep, "artifactId") == "groovy-sandbox"]
    require(len(deps) == 1, "Declare one direct sandbox dependency")
    dep = deps[0]
    require(value(dep, "version") == "1.20", "Use the patched historical sandbox release")
    require(value(dep, "scope", "compile") == "compile" and value(dep, "type", "jar") == "jar"
            and not value(dep, "classifier"), "Use the default sandbox artifact at compile and runtime")
    exclusions = {(value(e, "groupId"), value(e, "artifactId"))
                  for e in dep.findall("p:exclusions/p:exclusion", ns)}
    require(("org.codehaus.groovy", "groovy") in exclusions, "Retain the host Groovy exclusion")


def traversal_exports(root):
    load = adapter("C038").load
    for platform in ("linux", "macos", "freebsd", "redox", "windows"):
        exported = load(root, platform)["exports_safe_traversal"]
        require(exported == (platform in {"linux", "macos", "freebsd"}),
                f"Check the public traversal module on {platform}")
