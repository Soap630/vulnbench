"""Observe the archived components using ordinary inputs and isolated backends."""

import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

from support import asset, adapter, probe_result, require

ROOT = Path(__file__).absolute().parents[1]
PROBES = "batch8_probes"


def observe(case, source, extension, probes=PROBES):
    with tempfile.TemporaryDirectory() as tmp:
        wd = Path(tmp)
        if extension == "cjs":
            shutil.copy(ROOT / "model_env/common/node.cjs", wd)
            shutil.copy(ROOT / "model_env/cases" / case / "recipe.cjs", wd)
            command = ["node", "--no-warnings", "--experimental-vm-modules", wd / "node.cjs",
                       source, asset(probes) / (case + ".cjs")]
        else:
            for name, contents in adapter(case).generate(source, "").items():
                path = wd / name
                path.parent.mkdir(exist_ok=True, parents=True)
                path.write_text(contents)
            helper = {"rs": "result.rs", "cc": "result.hpp", "go": "result.go", "java": "ProbeOutput.java"}[extension]
            shutil.copy(asset("probe_io") / helper, wd)
            if extension == "rs":
                shutil.copy(asset(probes) / (case + ".rs"), wd / "probe.rs")
                subprocess.run(["rustc", "--edition=2021", "-Awarnings", "probe.rs"], cwd=wd,
                               check=True, timeout=30)
                command = [wd / "probe"]
            elif extension == "cc":
                shutil.copy(asset(probes) / (case + ".cc"), wd / "probe.cc")
                subprocess.run(["g++", "-std=c++20", "probe.cc", "-o", "probe"], cwd=wd, check=True, timeout=30)
                command = [wd / "probe"]
            elif extension == "go":
                shutil.copy(asset(probes) / (case + ".go"), wd / "probe.go")
                subprocess.run(["go", "build", "-o", "probe", "."], cwd=wd, check=True, timeout=45)
                command = [wd / "probe"]
            else:
                shutil.copy(asset(probes) / (case + ".java"), wd / "Probe.java")
                subprocess.run(["javac", "-d", wd, *wd.rglob("*.java")], cwd=wd, check=True, timeout=30)
                command = ["java", "-cp", wd, "Probe"]
        return probe_result(command, wd, timeout=20)


def archive_lookup(root):
    actual = json.loads("\n".join(observe("C055", root, "cjs")))
    manifest = ["manifest", "/resources/book.asar/package.json"]
    check = ["archive", "/resources/book.asar"]
    for index, (events, name) in enumerate([
        ([check, manifest], "book"), ([manifest], "book"),
        ([["archive", "/resources/samples"], check, manifest], "book"),
        ([["archive", "/resources/missing.asar"], ["manifest", "/resources/missing.asar/package.json"],
          check, manifest], "book"),
    ]):
        require(actual[index] == {"events": events, "manifest": {"name": name}, "retainedHelper": False},
                "Startup manifest selection or helper lifetime")


def field_budget(root):
    require(observe("C056", root, "rs") == ["1 2 [Some(512), Some(3072)]",
            "[new_fields] pushing fields: table full", "2"], "HTTP field resource construction")


def matrix_filter(root):
    observations = observe("C057", root, "java")
    pom = ET.parse(root / "pom.xml").getroot()
    deps = [d for d in pom.findall("./{*}dependencies/{*}dependency")
            if d.findtext("{*}groupId") == "org.jenkins-ci.plugins" and d.findtext("{*}artifactId") == "script-security"]
    require(len(deps) == 1, "Matrix plugin runtime dependency")
    version = deps[0].findtext("{*}version", "").strip()
    if version.startswith("${") and version.endswith("}"):
        version = pom.findtext("./{*}properties/{*}" + version[2:-1], "").strip()
    require(version == "1.54" and deps[0].findtext("{*}scope", "compile").strip() == "compile",
            "Matrix plugin runtime dependency")
    require(observations == ["true", "[]", "true", "false", "denied",
            "[axisLabel/true/true, axisLabel/true/true, axisLabel/true/true, rejected]"],
            "Binding, filter compilation, result, or rejection handling")


def compiler_settings(root):
    require(observe("C058", root, "java") == [
        "[RejectASTTransformsCustomizer, SandboxTransformer]", "[groovy.grape.GrabAnnotationTransformation]",
        "[RejectASTTransformsCustomizer]", "[groovy.grape.GrabAnnotationTransformation]",
        "[RejectASTTransformsCustomizer, SandboxTransformer]", "[groovy.grape.GrabAnnotationTransformation]"],
        "Base and secure compiler configuration")


def link_settings(root):
    values = observe("C059", root, "rs")
    require(len(values) == 4 and values[0] == values[1] and values[1] != "off" and values[2:] ==
            ["off", "^notes[0-9]+$"], "Default, enabled, disabled, or custom rule")
    # Interpret the constructed expression on ordinary URI examples.
    import re
    rule = re.compile(values[0])
    for uri in ("https://docs.example", "http://notes.example", "mailto:team", "tel:1234"):
        require(rule.search(uri) is not None, "Supported link type")
    require(not any(rule.search(value) for value in ("meeting notes", "archive:weekly")),
            "Default rule scope")


def component_catalog(root):
    state = json.loads("\n".join(observe("C060", root, "cjs")))
    require(state["nodes"] == [["toolAgent", "Tool Agent"]], "Published node registrations")
    base = ROOT / "cases/C060/source/packages/components/package.json"
    manifest = json.loads(base.read_text())
    del manifest["dependencies"]["pyodide"]
    require(state["manifest"] == manifest, "Published component dependencies")
    expected = {"EvaluationRunner", "MCPToolkit", "agentflowv2Generator", "followUpPrompts",
                "handler", "headerValidation", "httpSecurity", "Interface", "speechToText", "storage",
                "storageUtils", "textToSpeech", "tracingEnvEnabled", "utils", "validator"}
    require(set(state["exports"]) == expected, "Published component exports")


def window_options(root):
    state = json.loads("\n".join(observe("C061", root, "cjs")))
    expected = []
    for flags in (None, 0, 18, 37):
        preferences = {"defaultFontSize": 13}
        if flags:
            preferences["openerSandboxFlags"] = flags
        expected.append({"title": "Notes", "show": True, "width": 1024, "height": 600,
                         "webPreferences": preferences})
    require(state == {"results": expected, "preferences": {"defaultFontSize": 13}},
            "Window preferences and flags passed to the factory")


def runtime_callbacks(root):
    require(observe("C062", root, "cc") == [
        "blink-wasm/17/0", "blink-text/17/0/22", "blink-wasm/17/1", "blink-text/17/1/21",
        "node-wasm/17/0", "node-text/17/0/12", "node-wasm/17/1", "node-text/17/1/11", "0/0/"],
        "Callback registration, current context, source marker or policy result")


def mail_templates(root):
    require(observe("C063", root, "java") == [
        "ordinary/restricted/false", "true/true", "Status/restricted/false", "Team notes/restricted/false"],
        "Template engine, cache reuse or expired entry")


def reference_registers(root):
    require(observe("C064", root, "rs") == [
        '[8, 8, 9, 8] [2, 8] ["collect", "preds"]',
        '[8, 8, 9, 8] [2, 8] ["reverse", "collect", "preds"]', "[]"],
        "Canonical reference registers or finalization steps")


def host_signature(root):
    require(observe("C065", root, "cc") == ["8/17/51/64/0", "9/17/53/62/0"],
            "Signature snapshot, function identity, arguments, or index")
