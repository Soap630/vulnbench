"""Wave 0 automated OS-tier and build-engine triage for uncurated 302-survey groups."""

import argparse
import csv
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

EXCLUDED_PROJECTS = {
    "electron/electron",
    "Electron",
    "Asana Desktop",
    "Docker Desktop",
    "SepineTam/mcp-for-stata",
    "apache/cordova-plugin-inappbrowser",
    "cordova-plugin-ionic-webview",
    "silkimen/cordova-plugin-advanced-http",
    "ionic-team/capacitor",
    "miguelpruivo/flutter_file_picker",
    "home-assistant/android; home-assistant/iOS",
}

WIN_PATH_TOKENS = ("win32", "windows", "_windows.go", ".bat", ".cmd", "cmd.exe", "powershell", "ntfs", "wsl")
MAC_PATH_TOKENS = ("darwin", "macos", "_darwin.go", "osx.rs", "cocoa", ".mm", "plist")


def gh_api_json(endpoint):
    proc = subprocess.run(
        ["gh", "api", endpoint],
        capture_output=True,
        text=True,
        timeout=30,
    )
    if proc.returncode != 0:
        return None, proc.stderr.strip()[:200]
    try:
        return json.loads(proc.stdout), None
    except json.JSONDecodeError as exc:
        return None, str(exc)


def detect_engine(files, repo_langs):
    exts = {Path(f).suffix.lower() for f in files}
    names = {Path(f).name.lower() for f in files}
    if ".rs" in exts or "Cargo.toml" in names or "Rust" in repo_langs:
        return "cargo_pkg"
    if ".go" in exts or "go.mod" in names or "Go" in repo_langs:
        return "go_pkg"
    if ".java" in exts or ".groovy" in exts or "pom.xml" in names or "Java" in repo_langs:
        if any(e in exts for e in (".c", ".cc", ".cpp", ".h")):
            return "jni"
        return "maven"
    if ".py" in exts or "pyproject.toml" in names or "setup.py" in names or "Python" in repo_langs:
        return "python"
    if any(e in exts for e in (".ts", ".tsx", ".js", ".mjs", ".cjs")):
        return "node"
    if any(e in exts for e in (".c", ".cc", ".cpp", ".h", ".hpp")):
        return "cpp_module"
    return "unknown"


def triage_commit_diff(repo, fix_commit):
    data, err = gh_api_json(f"repos/{repo}/commits/{fix_commit}")
    if err or not data:
        return {"error": err or "empty"}
    parents = [p["sha"] for p in data.get("parents", [])]
    base_commit = parents[0] if parents else ""
    msg = (data.get("commit", {}).get("message", "") or "").splitlines()[0]
    files = data.get("files", [])
    filenames = [f["filename"] for f in files]
    patches = "\n".join((f.get("patch") or "") for f in files[:15])
    lower_all = (msg + "\n" + "\n".join(filenames) + "\n" + patches).lower()

    # Check if fix ONLY touches windows-specific or macos-specific files/branches
    code_files = [
        fn for fn in filenames
        if not any(t in fn.lower() for t in ("test", "spec", "changelog", "readme", "doc/", "docs/", ".md"))
    ]
    if not code_files:
        code_files = filenames

    win_only_files = all(any(tok in fn.lower() for tok in ("win", "nt.", "msvc", ".bat")) for fn in code_files) if code_files else False
    mac_only_files = all(any(tok in fn.lower() for tok in ("mac", "darwin", "osx", "apple")) for fn in code_files) if code_files else False

    win_signals = [tok for tok in WIN_PATH_TOKENS if tok in lower_all]
    mac_signals = [tok for tok in MAC_PATH_TOKENS if tok in lower_all]

    # Heuristic OS tier
    os_hint = "likely_linux_tier1"
    if mac_only_files:
        os_hint = "likely_macos_tier3"
    elif win_only_files:
        os_hint = "likely_windows_tier2"
    elif win_signals and not any(tok in lower_all for tok in ("linux", "posix", "unix")):
        os_hint = "review_windows_signal"

    return {
        "base_commit": base_commit,
        "parent_count": len(parents),
        "subject": msg[:120],
        "file_count": len(filenames),
        "code_files": code_files[:6],
        "engine_hint": detect_engine(code_files, ""),
        "os_hint": os_hint,
        "win_signals": win_signals[:4],
        "mac_signals": mac_signals[:4],
        "additions": data.get("stats", {}).get("additions", 0),
        "deletions": data.get("stats", {}).get("deletions", 0),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--status",
        default="commit_pair_located",
        help="Comma-separated evidence_status values to triage",
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=ROOT / "curation" / "triage-wave1.json",
    )
    args = parser.parse_args()
    wanted = {s.strip() for s in args.status.split(",") if s.strip()}

    with (ROOT / "curation" / "coverage-302.csv").open(newline="", encoding="utf-8") as fh:
        rows = list(csv.DictReader(fh))

    results = []
    for r in rows:
        if r["evidence_status"] not in wanted:
            continue
        if r["project"] in EXCLUDED_PROJECTS:
            continue
        repo = r["candidate_repo"] or r["project"]
        fix = r["fix_commit"]
        entry = {
            "group": int(r["group"]),
            "project": r["project"],
            "repo": repo,
            "evidence_status": r["evidence_status"],
            "category": r["category"],
            "platform_mechanism": r["platform_mechanism"],
            "language_mechanism": r["language_mechanism"],
            "identifiers": r["identifiers"],
            "fix_commit": fix,
            "appendix_sources": r["appendix_sources"],
        }
        if repo and fix and "/" in repo:
            entry["diff_info"] = triage_commit_diff(repo, fix)
        else:
            entry["diff_info"] = {"note": "needs_commit_lookup"}
        results.append(entry)
        di = entry["diff_info"]
        print(
            f"G{entry['group']:>3} | {repo:<36} | {di.get('os_hint', 'n/a'):<22} | "
            f"{di.get('engine_hint', 'n/a'):<10} | files={di.get('file_count', '-'):>2} | "
            f"{di.get('subject', di.get('error', ''))[:55]}",
            flush=True,
        )

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(results, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"\nWrote {len(results)} triage records to {args.out}")


if __name__ == "__main__":
    main()
