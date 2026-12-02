"""Exercise production configuration and data-copy contracts on inert fixture objects."""

import json
from pathlib import Path

from batch8_checks import observe
from support import require

PROBES = "batch9_probes"


def same_json(first, second):
    return json.dumps(first, sort_keys=True) == json.dumps(second, sort_keys=True)


def packaging(root):
    records = observe("C066", root, "cjs", PROBES)
    options = {"version": "1", "RunAsNode": False, "EnableNodeCliInspectArguments": False}
    targets = {"darwin": "Mattermost.app", "mas": "Mattermost.app",
               "win32": "Mattermost.exe", "linux": "mattermost"}
    expected = [[{"binary": f"/Build Output/{platform}/{target}", "options": options}]
                for platform, target in targets.items()]
    require(same_json([json.loads(line) for line in records], expected), "After-pack targets and V1 settings")


def timezone(root):
    results = observe("C067", root, "rs", PROBES)
    for row, expected, owns_zone in zip(results, ["Europe/Paris"] * 2 + ["none"] * 4,
                                        [True, True, False, True, True, True], strict=True):
        name, _, trace = row.partition("|")
        calls = trace.split(",")
        require(name == expected and calls.count("copy") == 1, "Timezone result and acquisition")
        require(calls.count("return-zone") == int(owns_zone) and "return-other" not in calls
                and (not owns_zone or calls[-1] == "return-zone"), "Return the owned reference after use")


def host_id(root):
    attempts = "/etc/hostid,/bin/kenv -q smbios.system.uuid"
    first, second, failure = observe("C068", root, "go", PROBES)
    require([first, second] == [
        "A17|<nil>|/etc/hostid", "B28|<nil>|" + attempts,
    ], "Host ID file priority or tool arguments")
    identifier, message, calls = failure.split("|", 2)
    require(not identifier and calls == attempts and "/etc/hostid" in message and "/bin/kenv" in message,
            "Report both attempted locations")


def template_defaults(root):
    require(observe("C069", root, "java", PROBES) == [
        "Probe/one.sql.ftl|ALLOWS_NOTHING_RESOLVER|computer|/",
        "Probe/two.sql.ftl|ALLOWS_NOTHING_RESOLVER|computer|/",
        "true", "DEFAULT",
    ], "Default instance and static template configurations, or explicit override")


def horizon_window_scope(root):
    name = "frontend/src-tauri/tauri.conf.json"
    baseline = Path(__file__).absolute().parents[1] / "cases/C070/source" / name
    expected = json.loads(baseline.read_text())
    policy, = expected["app"]["security"]["capabilities"]
    policy["windows"] = ["main"]
    del policy["remote"]
    require(json.loads((root / name).read_text()) == expected, "Main-window capability and preserved configuration")


def capture_fuses(root):
    observations = iter(json.loads(line) for line in observe("C071", root, "cjs", PROBES))
    require(next(observations) == ["^2.0.0", "./afterSign.js", "./afterPack.js"], "Build registration and dependencies")
    options = {"version": "1", "RunAsNode": False, "EnableNodeOptionsEnvironmentVariable": False,
               "EnableNodeCliInspectArguments": False, "EnableCookieEncryption": True,
               "EnableEmbeddedAsarIntegrityValidation": False, "OnlyLoadAppFromAsar": False,
               "LoadBrowserProcessSpecificV8Snapshot": False, "GrantFileProtocolExtraPrivileges": True}
    for filename in ("Capture Notes.app/Contents/MacOS/Capture Notes", "Capture Notes", "Capture Notes.exe"):
        require(same_json(next(observations), [{"file": "/pack/" + filename, "options": options}]), "Packaged binary and fuse settings")
        require(next(observations) == [], "Skip missing output")


def jupyter_fuses(root):
    values = iter(json.loads(line) for line in observe("C072", root, "cjs", PROBES))
    require(next(values) == "^2.1.1", "Fuses development dependency")
    options = {"version": "1", "RunAsNode": False, "EnableNodeOptionsEnvironmentVariable": False,
               "EnableNodeCliInspectArguments": False, "EnableCookieEncryption": True}
    for index, name in enumerate(("Research Desk.app/Contents/MacOS/Research Desk", "Research Desk.exe",
                                  "desk-bin", "desk-pkg", "Research Desk")):
        path = "/dist/" + name
        call = {"file": path, "options": {**options, "resetAdHocDarwinSignature": index == 0}}
        observed = next(values)
        if index != 0 and len(observed["calls"]) == 1:
            observed["calls"][0]["options"].setdefault("resetAdHocDarwinSignature", False)
        require(same_json(observed, {"calls": [call], "error": None}), "Packaging options, fallback name or Darwin signature")
        missing = next(values)
        require(not missing["calls"] and path in (missing["error"] or ""), "Missing output diagnostic")
