"""Evaluate the actual build and platform configuration, offline."""

import json
import re
import xml.etree.ElementTree as ET
from component import ComponentError
from support import require, source


def desktop_build_options(root):
    path = root / "packages/desktop-electron/package.json"
    manifest = json.loads(path.read_bytes())
    require(isinstance(manifest, dict), "Expected a desktop package manifest")
    build = manifest.get("build")
    require(isinstance(build, dict), "Expected a desktop build configuration")
    fuses = build.get("electronFuses")
    require(isinstance(fuses, dict), "Declare the desktop Electron fuse options")
    for key in ("runAsNode", "enableNodeOptionsEnvironmentVariable", "enableNodeCliInspectArguments"):
        require(fuses.get(key) is False, f"{key} must be disabled with a JSON boolean")
    require(manifest.get("main") == "build/desktop-electron/index.js", "Preserve the desktop entry point")
    require(build.get("appId") == "com.actualbudget.actual", "Preserve the application ID")
    mac = build.get("mac")
    require(isinstance(mac, dict), "Preserve the macOS package configuration")
    targets = mac.get("target")
    architectures = set()
    for target in targets if isinstance(targets, list) else [targets]:
        if isinstance(target, dict) and target.get("target") == "dmg":
            arch = target.get("arch", [])
            for item in arch if isinstance(arch, list) else [arch]:
                if isinstance(item, str):
                    architectures.add(item)
    require({"x64", "arm64"} <= architectures, "Preserve both DMG architectures")


def sdk_dependency(root):
    xml = ET.fromstring(source(root, "pom.xml"))
    ns = {"p": "http://maven.apache.org/POM/4.0.0"}
    deps = [
        d
        for d in xml.findall("p:dependencies/p:dependency", ns)
        if d.findtext("p:groupId", "", ns) == "software.amazon.awssdk.crt"
        and d.findtext("p:artifactId", "", ns) == "aws-crt"
    ]
    require(len(deps) == 1, "SDK must declare one effective CRT dependency")
    d = deps[0]
    version = d.findtext("p:version", "", ns).strip()
    prop = re.fullmatch(r"\$\{([\w.-]+)\}", version)
    if prop:
        version = xml.findtext("p:properties/p:" + prop[1], "", ns).strip()
    require(re.fullmatch(r"\d+\.\d+\.\d+", version), "CRT release must be pinned")
    # Maven Central's published 0.12 line ends at 0.12.8 and skips 0.12.7.
    require(
        version == "0.12.8",
        "Use a published, corrected CRT in this historical SDK's 0.12 line",
    )
    require(
        d.findtext("p:scope", "compile", ns) in {"compile", "runtime"},
        "CRT must reach the runtime",
    )


def activity_metadata(root):
    text = re.sub(
        r"/\*.*?\*/|//[^\n]*",
        "",
        source(root, "AuthenticationAgentActivity.cs"),
        flags=re.S,
    )
    attr = re.search(
        r"\[Activity\s*\(([^)]*)\)\]\s*internal\s+class\s+AuthenticationAgentActivity\s*:\s*Activity",
        text,
        re.S,
    )
    require(attr, "Android authentication Activity must remain registered")
    require(
        re.search(r"\bExported\s*=\s*false\b", attr[1]),
        "Embedded authentication Activity must be private",
    )
    require(
        all(
            x in attr[1]
            for x in ["ConfigChanges.ScreenSize", "ConfigChanges.Orientation"]
        ),
        "Preserve rotation and screen size handling",
    )


def rewrite_rules(root):
    for name in [".htaccess", "htaccess.txt"]:
        rules = []
        conditions = []
        for line in source(root, name).splitlines():
            parts = line.split()
            if not parts or parts[0].startswith("#"):
                continue
            if parts[0].lower() == "rewritecond":
                conditions.append(parts)
                continue
            if parts[0].lower() != "rewriterule":
                continue
            active, conditions = conditions, []
            if len(parts) not in (3, 4):
                raise ComponentError(f"Invalid RewriteRule in {name}")
            if len(parts) == 3:
                continue
            flags = {f.upper() for f in parts[3].strip("[]").split(",")}
            if "F" in flags or "FORBIDDEN" in flags:
                # Model the single URI exclusion used for public media in the template.
                # Compound request- and filesystem-dependent rules are outside this check.
                exclusion = None
                if active:
                    if len(active) != 1:
                        continue
                    condition = active[0]
                    if len(condition) not in (3, 4) or condition[1] != "%{REQUEST_URI}" or not condition[2].startswith("!"):
                        continue
                    options = condition[3].upper().strip("[]").split(",") if len(condition) == 4 else []
                    if set(options) - {"NC", "NOCASE"}:
                        continue
                    exclusion = re.compile(condition[2][1:], re.I if options else 0)
                pattern = re.compile(parts[1], re.I if flags & {"NC", "NOCASE"} else 0)
                rules.append((pattern, exclusion))

        def denied(label):
            return any(pattern.search(label) and (exclusion is None or not exclusion.search("/" + label))
                       for pattern, exclusion in rules)

        for label in [
            "logs/april.txt",
            "user/accounts/sample",
            "user/data/catalog.bin",
            "user/pages/summary.yaml",
            "vendor/sample.yml",
            "notes.md",
            "LICENSE.txt",
        ]:
            for variant in [label, label.upper(), label.swapcase()]:
                require(
                    denied(variant),
                    "Deny-rule identity must be independent of case",
                )
        public_assets = ["images/photo.png", "assets/main.css", "user/pages/photo.jpg"]
        if name == "htaccess.txt":
            public_assets.append("user/data/photo.png")
        for label in public_assets:
            require(
                not denied(label),
                "Public asset must stay available",
            )


def installer(root):
    text = source(root, "allowOnlyOneInstallerInstance.nsh")
    # Select the per-user branch of the shipped template.
    text = re.sub(
        r"!ifdef\s+INSTALL_MODE_PER_ALL_USERS\b.*?!else(.*?)!endif",
        r"\1",
        text,
        flags=re.S | re.I,
    )
    invocations = []
    for line in text.splitlines():
        m = re.match(r"\s*nsExec::Exec\s+(.+)", line, re.I)
        if m:
            invocations.append(m[1].strip().strip(chr(96) + "'").strip().lower())
    require(len(invocations) >= 3, "Preserve process listing and both shutdown paths")
    require(
        any("tasklist" in v for v in invocations)
        and sum("taskkill" in v for v in invocations) >= 2,
        "Keep process selection and shutdown actions",
    )
    system_prefixes = (r"%systemroot%\system32", r"$windir\system32", r"$sysdir")
    for line in invocations:
        command = line.lstrip('"')
        require(
            any(command.startswith(prefix + "\\cmd.exe") for prefix in system_prefixes),
            "Installer interpreter must be explicitly located in the system directory",
        )
        if "tasklist" in command:
            rhs = command.partition("|")[2].strip().lstrip('"')
            require(
                any(
                    rhs.startswith(prefix + "\\find.exe") for prefix in system_prefixes
                ),
                "Process-list filter must also use a system tool",
            )
