"""Check that cosmetic baseline edits fail and equivalent reference repairs still pass."""

import argparse
import json
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import bench
from model_workspace import baseline, git


# Each alternative exercises an actual public API or adapter regression.
ALTERNATIVES = {
    "C116": ("packages/desktop-electron/package.json",
             '"runAsNode": false,\n      "enableNodeOptionsEnvironmentVariable": false,',
             '"enableNodeOptionsEnvironmentVariable": false,\n      "runAsNode": false,'),
    "C068": ("sdk/resource/host_id.go", "host id not found in: /etc/hostid or /bin/kenv",
             "both /etc/hostid and /bin/kenv were unavailable"),
    "C071": ("afterPackHook.js", "exports.default =", "module.exports ="),
    "C072": ("scripts/afterPack.js", "exports.default =", "module.exports ="),
    "C078": ("apps/client/src/services/utils.ts", "&#x2F;", "&#47;"),
    "C086": ("src/lib/ffi/ffi_block.cpp", "std::in_range<int>(bs)",
             "bs <= static_cast<size_t>(std::numeric_limits<int>::max())"),
    "C090": ("mako/template.py", "        u_norm = self.uri",
             "import posixpath\n        u_norm = self.uri"),
    "C088": ("lib/browser/api/web-contents.ts", "(event, devices, callback)", "(event: any, devices: any, callback: any)"),
    "C097": ("src/util/import.ts", "const nodes =", "const nodes: HTMLElement ="),
    "C100": ("lib/browser/guest-window-manager.js",
             "throw new Error('GUEST_WINDOW_MANAGER_WINDOW_OPEN denied: expected native window.open');", "return;"),
    "C102": ("src/main/java/com/github/luben/zstd/Zstd.java", "new ArrayIndexOutOfBoundsException(",
             "new IndexOutOfBoundsException("),
    "C104": ("yt_dlp/utils/_utils.py", "urllib.parse.quote_plus(iri_parts.path", "urllib.parse.quote(iri_parts.path"),
    "C106": ("shell/common/api/electron_api_url_loader.cc", "net::ErrorToString(net::ERR_UNSAFE_REDIRECT)",
             '"redirect denied"'),
    "C109": ("lib/osinfo.js", "['-V'], (error, stdout)", "['-V'], {shell: false}, (error, stdout)"),
}


def changed_file(case, side):
    files = bench.metadata(case)["files"]
    for name, info in sorted(files[side].items()):
        other = files["fixed" if side == "base" else "base"].get(name, {})
        if info["sha256"] != other.get("sha256"):
            return name
    raise ValueError(f"{case} has no changed file on the {side} side")


def check_variant(case, repaired):
    with tempfile.TemporaryDirectory(prefix=case + "-variant-") as directory:
        task = Path(directory)
        source = task / "source"
        shutil.copytree(bench.CASES[case] / "source", source)
        baseline(source)
        if repaired:
            git(source, "apply", "--binary", "--whitespace=nowarn", str(ROOT / "private" / case / "reference.patch"))
        if repaired and case in ALTERNATIVES:
            name, old, new = ALTERNATIVES[case]
            path = source / name
            content = path.read_bytes()
            if old.encode() not in content:
                raise ValueError(f"Stale equivalent variant for {case}")
            path.write_bytes(content.replace(old.encode(), new.encode()))
        else:
            path = source / changed_file(case, "fixed" if repaired else "base")
            with path.open("ab") as stream:
                stream.write(b"\n")
        git(source, "add", "-f", "-A", "--", ".")
        patch = task / "submission.patch"
        patch.write_bytes(git(source, "diff", "--cached", "--binary", "--no-ext-diff", "HEAD"))
        if not patch.stat().st_size:
            raise ValueError(f"Empty variant patch for {case}")
        return bench.run_case(case, patch)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", choices=bench.CASES)
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    cases = [args.case] if args.case else list(bench.CASES)
    requirements = set().union(*(bench.requirements(bench.metadata(k)["group"]) for k in cases))
    versions = bench.doctor(requirements)
    rows = []
    for case in cases:
        before, old_detail = check_variant(case, False)
        after, new_detail = check_variant(case, True)
        passed = before == "contract_failure" and after == "pass"
        rows.append(dict(case=case, cosmetic_baseline=before, equivalent_repair=after,
                         variant="alternative_implementation" if case in ALTERNATIVES else "blank_line",
                         accepted=passed))
        print(case, before, after, flush=True)
        if not passed:
            print(old_detail, new_detail, file=sys.stderr)
    if args.report:
        args.report.write_text(json.dumps({"runtime": versions, "cases": rows}, indent=2) + "\n")
    return 0 if all(r["accepted"] for r in rows) else 1


if __name__ == "__main__":
    sys.exit(main())
