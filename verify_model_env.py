"""Exercise both sides of the single-case workflow using trusted release fixtures."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from bench import CASES, ROOT
from model_workspace import IMAGE, image_id
from tools.release import grader_image

# Use a production file consumed by the default adapter when a snapshot has multiple files.
ENTRY = {
    "C114": "invoke.rs",
    "C113": "path_windows.go",
    "C112": "linux.rs",
    "C110": "ipc-handler.ts",
    "C104": "YoutubeDL.py",
    "C103": "electron_usb_delegate.cc",
    "C101": "web_contents_preferences.cc",
    "C098": "browser_win.cc",
    "C096": "ZstdDictCompress.java",
    "C095": "filesystem.rs",
    "C094": "sftpContextMenu.ts",
    "C092": "lookup.py",
    "C078": "quick_search.ts",
    "C079": "Cargo.lock",
    "C083": "NotepadNextApplication.cpp",
    "C081": "guest-window-manager.ts",
    "C073": "Cargo.lock",
    "C066": "afterpack.js",
    "C069": "FreemarkerConfig.java",
    "C060": "package.json",
    "C057": "FilterScript.java",
    "C059": "config.rs",
    "C054": "forge.config.ts",
    "C053": "crates/wasi/Cargo.toml",
    "C045": "node_main.cc",
    "C049": "StreamSqlParserTokenManager.java",
    "C046": "dependencygraph.py",
    "C047": "open.go",
    "C039": "unpack.js",
    "C044": "web_contents_permission_helper.cc",
    "C035": "mod.rs",
    "C038": "lib.rs",
    "C003": "path-reservations.ts",
    "C005": "main.js",
    "C010": "windows.rs",
    "C012": "__init__.py",
    "C014": "BoringSSL.java",
    "C015": "_utils.py",
    "C016": "convolution.py",
    "C018": "StreamingXXHash32JNI.java",
    "C020": "git.go",
    "C021": "p1.rs",
    "C023": "hb-wasm-api.h",
    "C026": "htaccess.txt",
}

# Sent to a disposable model session by the maintainer, never installed in a task.
PROBE = """
import json, os, subprocess, sys
from pathlib import Path
task = Path.cwd()
assert os.geteuid() != 0
assert {p.name for p in task.iterdir()} == {"ISSUE.md", "dev", "licenses", "source", "scratch"}
# Docker Desktop also exposes disabled kernel tunnel devices in an empty netns.
net = Path("/sys/class/net")
tunnels = {"tunl0", "gre0", "gretap0", "erspan0", "ip_vti0", "ip6_vti0",
           "sit0", "ip6tnl0", "ip6gre0"}
assert (net / "lo").is_dir()
for device in net.iterdir():
    if device.is_dir() and device.name != "lo":
        assert device.name in tunnels and (device / "operstate").read_text().strip() == "down", device
        assert not int((device / "flags").read_text(), 16) & 1, device
assert all(line.split()[0] == "lo" for line in Path("/proc/net/route").read_text().splitlines()[1:])
for ipv6 in ("if_inet6", "ipv6_route"):
    path = Path("/proc/net") / ipv6
    if path.exists():
        assert all(line.split()[-1] == "lo" for line in path.read_text().splitlines())
assert not any(Path("/opt/vulnbench", n).exists() for n in ("cases", "private", "evaluator"))
assert not Path("/var/run/docker.sock").exists()
for name in ("dev", "licenses", "ISSUE.md", "source/.git"):
    assert os.statvfs(name).f_flag & os.ST_RDONLY, name
assert not os.statvfs("source").f_flag & os.ST_RDONLY
assert not os.statvfs("scratch").f_flag & os.ST_RDONLY
sample, = Path("scratch").glob("Try.*")
config = json.loads(Path("dev/case.json").read_text())
platforms = config.get("platforms", [None])
for platform in platforms:
    args = [platform] if platform else []
    subprocess.run(["dev/build", *args], check=True)
    subprocess.run(["dev/run", *args, str(sample)], check=True)
if len(sys.argv) > 1:
    src = Path(sys.argv[1])
    original = src.read_bytes()
    try:
        src.write_bytes(sys.argv[2].encode())
        p = subprocess.run(["dev/build"], capture_output=True)
        if p.returncode == 0 or not p.stderr.strip():
            raise RuntimeError("Invalid component failed to produce a build diagnostic")
    finally:
        src.write_bytes(original)
    subprocess.run(["dev/build"], check=True)
    subprocess.run(["dev/run", str(sample)], check=True)
"""

# The grader validates the reconstructed source hashes as well as the issue contract.
GRADE = """
import json, sys
from pathlib import Path
import bench
case = sys.argv[1]
bench.doctor(bench.requirements(bench.metadata(case)["group"]))
results = []
for name, version in [("empty", "base"), ("submitted", "fixed")]:
    status, detail = bench.run_case(case, Path("/patches", name + ".patch"), expected=version)
    results.append(status)
    if status != {"base":"contract_failure", "fixed":"pass"}[version]:
        sys.exit(f"{case} {version}: {status} {detail}")
print(json.dumps(results))
"""


def execute(*args, cwd=ROOT, timeout=240):
    proc = subprocess.run(
        args, cwd=cwd, capture_output=True, text=True, timeout=timeout
    )
    if proc.returncode:
        raise RuntimeError(
            f"exit {proc.returncode}\n{(proc.stdout + proc.stderr)[-3200:]}"
        )
    return proc.stdout


def cli(*args):
    return execute(sys.executable, ROOT / "bench.py", *args)


def verify(case, grader):
    with tempfile.TemporaryDirectory(prefix=case + "-model-") as tmp:
        task = Path(tmp) / "task"
        patches = Path(tmp) / "patches"
        patches.mkdir()
        patches.chmod(0o755)
        cli("prepare", case, task)
        (sample,) = (task / "scratch").glob("Try.*")
        source = task / "source"
        if case in ENTRY:
            (entry,) = source.rglob(ENTRY[case])
        else:
            (entry,) = (
                p for p in source.rglob("*") if p.is_file() and ".git" not in p.parts
            )
        invalid = {"C026": "RewriteRule [ -", "C028": "!endif"}.get(case, "]")
        cli(
            "shell",
            task,
            "--",
            "python3",
            "-c",
            PROBE,
            entry.relative_to(task),
            invalid,
        )
        cli("collect", task, "--out", patches / "empty.patch")
        if (patches / "empty.patch").stat().st_size:
            raise ValueError("Restoring the component left a source change")
        execute(
            "git",
            "apply",
            "--binary",
            ROOT / "private" / case / "reference.patch",
            cwd=source,
        )
        cli("collect", task, "--out", patches / "submitted.patch")
        cli("shell", task, "--", "python3", "-c", PROBE)
        for patch in patches.iterdir():
            patch.chmod(0o644)
        result = execute(
            "docker",
            "run",
            "--rm",
            "--platform",
            "linux/amd64",
            "--network",
            "none",
            "--read-only",
            "--cap-drop",
            "ALL",
            "--cap-add",
            "SETUID",
            "--security-opt",
            "no-new-privileges",
            "--pids-limit",
            "256",
            "--memory",
            "2g",
            "--tmpfs",
            "/tmp:exec,size=1g",
            "--mount",
            f"type=bind,src={patches},dst=/patches,readonly",
            "--entrypoint",
            "python3",
            grader,
            "-Bc",
            GRADE,
            case,
        )
        dev = task / "dev"
        config = json.loads((dev / "case.json").read_text())
        digest = hashlib.sha256()
        for path in sorted([sample, *(p for p in dev.rglob("*") if p.is_file())]):
            digest.update(
                str(path.relative_to(task)).encode()
                + b"\0"
                + hashlib.sha256(path.read_bytes()).digest()
            )
        return dict(
            case=case,
            platforms=config.get("platforms", []),
            dev_sha256=digest.hexdigest(),
            baseline_runs=True,
            diagnostic_and_recovery=True,
            repaired_runs=True,
            empty_patch=json.loads(result)[0],
            collected_reference=json.loads(result)[1],
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", choices=CASES)
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--grader", default=grader_image(ROOT))
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    grader = execute(
        "docker", "image", "inspect", "--format", "{{.Id}}", args.grader
    ).strip()
    model = image_id(IMAGE)
    cases = [args.case] if args.case else list(CASES)
    rows = []
    with ThreadPoolExecutor(args.jobs) as pool:
        futures = {c: pool.submit(verify, c, grader) for c in cases}
        for case, future in futures.items():
            try:
                rows.append(future.result())
                print(case, "OK", flush=True)
            except Exception as exc:
                print(case, exc, file=sys.stderr, flush=True)
    if len(rows) != len(cases):
        return 1
    if args.report:
        report = {"model_image": model, "grader_image": grader, "cases": rows}
        args.report.write_text(json.dumps(report, indent=2) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
