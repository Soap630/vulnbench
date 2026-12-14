"""Audit VM build manifests, provenance schemas, issue hygiene, and full-project real-env benchmark inventory."""

import argparse
import csv
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

import vm_eval

HEX40_RE = re.compile(r"^[0-9a-f]{40}$")
HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
CASE_ID_RE = re.compile(r"^C[0-9]{3}$")
ISSUE_LEAK_RE = re.compile(
    r"\b(?:CVE-\d{4}-\d+|GHSA-[a-z0-9]{4}-[a-z0-9]{4}-[a-z0-9]{4}|RUSTSEC-\d{4}-\d+|PYSEC-\d{4}-\d+)\b",
    re.IGNORECASE,
)
PROVENANCE_REQUIRED_KEYS = {
    "case_id",
    "group",
    "repo",
    "upstream_repo",
    "category",
    "platform_mechanism",
    "language_mechanism",
    "title",
    "description",
    "platform",
    "interaction",
    "verification_scope",
    "identifiers",
    "sources",
    "source_lookup_id",
    "base_commit",
    "fixed_commit",
    "upstream_commit_subject",
    "files",
    "licenses",
    "license_sources",
    "projection",
}
PROVENANCE_ALLOWED_KEYS = PROVENANCE_REQUIRED_KEYS | {
    "release_tag",
    "release_commit",
    "release_scope",
    "distribution_prefix",
}
VALID_CATEGORIES = {"仅跨平台", "仅跨语言", "两者兼具"}
README_TASK_MAP = {
    "code": "代码",
    "dependency": "依赖配置",
    "configuration": "声明配置",
    "code+configuration": "代码与配置",
}
README_FIDELITY_MAP = {
    "L1_full_project": "L1 完整项目",
    "L2_subsystem_compile": "L2 子模块编译",
}
README_ROW_RE = re.compile(
    r"^\|\s*(C\d{3})\s*\|\s*\[粗\]\(([^)]+)\)\s*/\s*\[细\]\(([^)]+)\)\s*\|\s*([^|]+?)\s*\|\s*`([^`]+)`\s*\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|\s*`([^`]+)`\s*\|$"
)

REQUIRED_RESULT_V2_KEYS = {
    "artifact_sha256",
    "backend",
    "boot_script_sha256",
    "build_exit_code",
    "build_status",
    "case_id",
    "dependencies_sha256",
    "fixed_commit",
    "guest",
    "kernel",
    "kernel_sha256",
    "memory_mib",
    "recipe_sha256",
    "rootfs_file",
    "scope",
    "source_sha256",
    "vm_exit_code",
}

REQUIRED_RESULT_MIN_KEYS = {
    "artifact_sha256",
    "build_exit_code",
    "build_status",
    "case_id",
    "dependencies_sha256",
    "fixed_commit",
    "guest",
    "kernel",
    "recipe_sha256",
    "scope",
    "source_sha256",
    "vm_exit_code",
}

# Explicit overrides where the vulnerability lives in OS-specific code or requires
# proprietary software even if the platform label looks broad.
CASE_OS_OVERRIDES = {
    "C006": (
        "tier3_macos_or_bsd",
        False,
        "漏洞在 illumos 账户查询 ABI；Debian Linux 构建未编译 illumos 目标分支",
    ),
    "C010": (
        "tier2_windows_vm",
        False,
        "漏洞位于 src/windows.rs 与 src/osx.rs；Debian Linux 构建未编译这两个目标文件",
    ),
    "C020": (
        "tier2_windows_vm",
        False,
        "Debian 下仅交叉编译出 Windows amd64 git-sizer.exe，未在 Windows 运行验证",
    ),
    "C032": (
        "tier4_mobile_or_proprietary",
        False,
        "漏洞位于 libavcodec/mediacodec_wrapper.c（Android MediaCodec JNI 封装，依赖 Android NDK <media/NdkMediaFormat.h>/<android/native_window_jni.h> 与 android.media.MediaFormat），超出 Debian Linux 客机范围",
    ),
    "C040": (
        "tier2_windows_vm",
        False,
        "补丁仅修改 sys.platform == 'win32' 分支（open_read_without_oplock_wait），Linux 分支无行为差异",
    ),
    "C051": (
        "tier4_mobile_or_proprietary",
        False,
        "仅验证 Python 包构建与导入，端到端执行需要单独授权的 Stata 程序",
    ),
    "C067": (
        "tier3_macos_or_bsd",
        False,
        "漏洞位于 src/tz_macos.rs（macOS CoreFoundation）；Debian Linux 构建未编译 Darwin 目标文件",
    ),
    "C085": (
        "tier1_linux_native",
        True,
        "以 '/' 开头的根路径越界可在真实 Linux 客机直接复现；'\\' 分支需在 Windows 补充验证",
    ),
}


def classify_os_tier(case_id, platform_text, upstream_repo):
    """Classify a benchmark case into its real-OS verification tier."""
    if case_id in CASE_OS_OVERRIDES:
        return CASE_OS_OVERRIDES[case_id]

    plat = (platform_text or "").strip()
    if any(tok in plat for tok in ("Android", "iOS")):
        return (
            "tier4_mobile_or_proprietary",
            False,
            f"目标平台为 {plat}，需对应移动系统模拟器/真机环境，超出 Linux 客机范围",
        )
    if plat in ("macOS", "BSD") or plat.startswith("BSD"):
        return (
            "tier3_macos_or_bsd",
            False,
            f"目标平台为 {plat}，Debian Linux 客机无法原生复现目标系统运行时行为",
        )
    if "Windows" in plat and not any(tok in plat for tok in ("Linux", "Unix")):
        return (
            "tier2_windows_vm",
            False,
            f"目标平台为 {plat}，需真实 Windows 客机验证 OS 行为（Linux 仅能覆盖构建/跨平台静态检查）",
        )
    if "Cygwin" in plat:
        return (
            "tier2_windows_vm",
            False,
            "目标平台含 Cygwin，需 Windows/Cygwin 路径语义环境做完整验证",
        )
    if "Windows" in plat and any(tok in plat for tok in ("Linux", "Unix")):
        return (
            "tier1_linux_native",
            True,
            f"目标平台含 {plat}：Linux 分支可在 Debian 客机原生验证，Windows/macOS 分支需对应客机补测",
        )
    if "macOS" in plat and "Linux" in plat:
        return (
            "tier1_linux_native",
            True,
            f"目标平台含 {plat}：Linux 分支可在 Debian 客机原生验证，macOS 分支需对应宿主机补测",
        )
    return (
        "tier1_linux_native",
        True,
        "可在 Debian Linux amd64 客机原生编译并执行真实运行时验证",
    )


def _sha256_file(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def validate_provenance(case_id, prov):
    """Validate a provenance.json object against private/provenance.schema.json rules."""
    errs = []
    if not isinstance(prov, dict):
        return [f"{case_id}: provenance.json must be a JSON object"]
    missing = PROVENANCE_REQUIRED_KEYS - set(prov.keys())
    if missing:
        errs.append(f"{case_id}: provenance.json missing required keys {sorted(missing)}")
    extra = set(prov.keys()) - PROVENANCE_ALLOWED_KEYS
    if extra:
        errs.append(f"{case_id}: provenance.json has disallowed keys {sorted(extra)}")
    if prov.get("case_id") != case_id or not CASE_ID_RE.match(str(prov.get("case_id", ""))):
        errs.append(f"{case_id}: provenance.json invalid case_id {prov.get('case_id')!r}")
    if not isinstance(prov.get("group"), int) or isinstance(prov.get("group"), bool) or prov["group"] < 1:
        errs.append(f"{case_id}: provenance.json invalid group {prov.get('group')!r}")
    if prov.get("category") not in VALID_CATEGORIES:
        errs.append(f"{case_id}: provenance.json invalid category {prov.get('category')!r}")
    for key in (
        "repo",
        "upstream_repo",
        "platform_mechanism",
        "language_mechanism",
        "title",
        "description",
        "platform",
        "interaction",
        "verification_scope",
        "upstream_commit_subject",
        "projection",
    ):
        if key in prov and not isinstance(prov[key], str):
            errs.append(f"{case_id}: provenance.{key} must be string")
    for key in ("identifiers", "sources", "licenses"):
        if key in prov and (
            not isinstance(prov[key], list) or not all(isinstance(v, str) for v in prov[key])
        ):
            errs.append(f"{case_id}: provenance.{key} must be list of strings")
    for key in ("base_commit", "fixed_commit", "release_commit"):
        if key in prov and (not isinstance(prov[key], str) or not HEX40_RE.match(prov[key])):
            errs.append(f"{case_id}: provenance.{key} must be 40-char lowercase git hash")
    if "source_lookup_id" in prov and prov["source_lookup_id"] is not None and not isinstance(
        prov["source_lookup_id"], str
    ):
        errs.append(f"{case_id}: provenance.source_lookup_id must be string or null")
    files = prov.get("files")
    if isinstance(files, dict):
        if set(files.keys()) != {"base", "fixed"}:
            errs.append(f"{case_id}: provenance.files must have exact keys base and fixed")
        else:
            for side in ("base", "fixed"):
                side_obj = files.get(side)
                if not isinstance(side_obj, dict):
                    errs.append(f"{case_id}: provenance.files.{side} must be object")
                    continue
                for rel, meta in side_obj.items():
                    if not isinstance(meta, dict):
                        errs.append(f"{case_id}: provenance.files.{side}[{rel}] must be object")
                        continue
                    extra_f = set(meta.keys()) - {"sha256", "git_blob", "projection", "upstream_lines"}
                    if extra_f:
                        errs.append(f"{case_id}: provenance.files.{side}[{rel}] has disallowed keys {sorted(extra_f)}")
                    if not isinstance(meta.get("sha256"), str) or not HEX64_RE.match(meta["sha256"]):
                        errs.append(f"{case_id}: provenance.files.{side}[{rel}] invalid sha256")
                    if not isinstance(meta.get("git_blob"), str) or not HEX40_RE.match(meta["git_blob"]):
                        errs.append(f"{case_id}: provenance.files.{side}[{rel}] invalid git_blob")
    elif "files" in prov:
        errs.append(f"{case_id}: provenance.files must be object")
    lic_sources = prov.get("license_sources")
    if isinstance(lic_sources, dict):
        for lname, meta in lic_sources.items():
            if not isinstance(meta, dict):
                errs.append(f"{case_id}: provenance.license_sources[{lname}] must be object")
                continue
            if {"sha256", "path", "base_git_blob"} - set(meta.keys()):
                errs.append(f"{case_id}: provenance.license_sources[{lname}] missing required fields")
            extra_l = set(meta.keys()) - {"sha256", "path", "base_git_blob", "upstream_lines"}
            if extra_l:
                errs.append(f"{case_id}: provenance.license_sources[{lname}] has disallowed keys {sorted(extra_l)}")
            if not isinstance(meta.get("sha256"), str) or not HEX64_RE.match(meta["sha256"]):
                errs.append(f"{case_id}: provenance.license_sources[{lname}] invalid sha256")
            blob = meta.get("base_git_blob")
            if blob is not None and (not isinstance(blob, str) or not HEX40_RE.match(blob)):
                errs.append(f"{case_id}: provenance.license_sources[{lname}] invalid base_git_blob")
    elif "license_sources" in prov:
        errs.append(f"{case_id}: provenance.license_sources must be object")
    return errs


def audit(root=ROOT):
    with (root / "cases.csv").open(newline="", encoding="utf-8") as handle:
        csv_cases = {row["case_id"]: row for row in csv.DictReader(handle)}

    recipes = json.loads((root / "vm/build/recipes.json").read_text(encoding="utf-8"))
    release = json.loads((root / "vm/build/release.json").read_text(encoding="utf-8"))
    snapshot = json.loads(
        (root / "reports/vm-build-results.json").read_text(encoding="utf-8")
    )
    snap_by_id = {entry["case_id"]: entry for entry in snapshot["cases"]}

    errors = []
    warnings = []

    missing_from_snapshot = sorted(set(csv_cases) - set(snap_by_id))
    if missing_from_snapshot:
        errors.append(
            f"reports/vm-build-results.json missing {len(missing_from_snapshot)} cases from cases.csv: "
            + ", ".join(missing_from_snapshot)
        )

    extra_in_snapshot = sorted(set(snap_by_id) - set(csv_cases))
    if extra_in_snapshot:
        errors.append(
            "reports/vm-build-results.json contains unknown cases: "
            + ", ".join(extra_in_snapshot)
        )

    v2_schema_cases = []
    legacy_schema_cases = []
    linux_mismatched_released = []
    verifiable_cases = []
    manifests_by_id = {}

    for case_id in sorted(recipes):
        case_dir = root / "cases" / case_id / "vm"
        manifest_path = case_dir / "manifest.json"
        result_path = case_dir / "result.json"
        bundle_path = case_dir / "bundle.json"
        if not manifest_path.is_file() or not result_path.is_file() or not bundle_path.is_file():
            errors.append(f"{case_id}: missing vm metadata file(s) under {case_dir}")
            continue

        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        manifests_by_id[case_id] = manifest
        result = json.loads(result_path.read_text(encoding="utf-8"))
        bundle = json.loads(bundle_path.read_text(encoding="utf-8"))
        csv_row = csv_cases.get(case_id)
        if csv_row is None:
            errors.append(f"{case_id}: present in recipes.json but missing from cases.csv")
            continue

        engine = recipes[case_id].get("engine")
        if not engine or not (root / "vm" / "build" / f"{engine}.sh").is_file():
            errors.append(f"{case_id}: missing build engine script vm/build/{engine}.sh")

        if manifest.get("fixed_commit") != csv_row["fixed_commit"]:
            errors.append(
                f"{case_id}: manifest fixed_commit {manifest.get('fixed_commit')} != cases.csv {csv_row['fixed_commit']}"
            )
        if result.get("fixed_commit") != csv_row["fixed_commit"]:
            errors.append(
                f"{case_id}: result fixed_commit {result.get('fixed_commit')} != cases.csv {csv_row['fixed_commit']}"
            )
        if bundle.get("case_id") != case_id or bundle.get("fixed_commit") != csv_row["fixed_commit"]:
            errors.append(f"{case_id}: bundle.json case_id or fixed_commit mismatch")
        bundle_sha = _sha256_file(bundle_path)
        allowed_deps_shas = {
            sha
            for sha in (manifest.get("dependencies_sha256"), manifest.get("dual_dependencies_sha256"))
            if sha
        }
        if bundle_sha not in allowed_deps_shas:
            errors.append(f"{case_id}: bundle.json sha256 {bundle_sha} does not match manifest.json")
        if result.get("build_status") != "passed" or result.get("vm_exit_code") != 0 or str(result.get("build_exit_code")) != "0":
            errors.append(f"{case_id}: released result.json does not record a passing build")

        image = manifest.get("image", {})
        for key in ("kernel", "rootfs", "initrd"):
            if key in image and image[key] not in release.get("guest_files", {}):
                errors.append(f"{case_id}: guest file {image[key]} missing from vm/build/release.json")

        result_keys = set(result.keys())
        missing_min = REQUIRED_RESULT_MIN_KEYS - result_keys
        if missing_min:
            errors.append(f"{case_id}: result.json missing minimum keys {sorted(missing_min)}")
        missing_v2 = REQUIRED_RESULT_V2_KEYS - result_keys
        if missing_v2:
            legacy_schema_cases.append({"case_id": case_id, "missing_keys": sorted(missing_v2)})
        else:
            v2_schema_cases.append(case_id)

        tier, linux_ok, caveat = classify_os_tier(
            case_id, csv_row["platform"], csv_row["upstream_repo"]
        )
        if not linux_ok:
            linux_mismatched_released.append(
                {
                    "case_id": case_id,
                    "project": csv_row["upstream_repo"],
                    "target_os_tier": tier,
                    "caveat": caveat,
                }
            )

        if (root / "cases" / case_id / "source").exists():
            errors.append(f"{case_id}: legacy snippet directory cases/{case_id}/source must not exist")
        if (root / "cases" / case_id / "ISSUE.md").exists():
            errors.append(f"{case_id}: legacy single-file cases/{case_id}/ISSUE.md must not exist")
        issue_texts = {}
        for issue_name in ("ISSUE_COARSE.md", "ISSUE_FINE.md"):
            issue_file = root / "cases" / case_id / issue_name
            if not issue_file.is_file():
                errors.append(f"{case_id}: missing cases/{case_id}/{issue_name}")
                continue
            text = issue_file.read_text(encoding="utf-8")
            if not text.strip():
                errors.append(f"{case_id}: empty cases/{case_id}/{issue_name}")
                continue
            issue_texts[issue_name] = text.strip()
            if ISSUE_LEAK_RE.search(text):
                errors.append(f"{case_id}: advisory identifier leak in cases/{case_id}/{issue_name}")
            if csv_row["fixed_commit"][:10].lower() in text.lower():
                errors.append(f"{case_id}: fixed_commit leak in cases/{case_id}/{issue_name}")
        if (
            "ISSUE_COARSE.md" in issue_texts
            and "ISSUE_FINE.md" in issue_texts
            and issue_texts["ISSUE_COARSE.md"] == issue_texts["ISSUE_FINE.md"]
        ):
            errors.append(f"{case_id}: ISSUE_COARSE.md and ISSUE_FINE.md must not be identical")

        prov_path = root / "private" / case_id / "provenance.json"
        if not prov_path.is_file():
            errors.append(f"{case_id}: missing private/{case_id}/provenance.json")
        else:
            prov = json.loads(prov_path.read_text(encoding="utf-8"))
            errors.extend(validate_provenance(case_id, prov))
            for field in (
                "case_id",
                "group",
                "upstream_repo",
                "base_commit",
                "fixed_commit",
                "category",
                "platform_mechanism",
                "language_mechanism",
                "title",
                "platform",
                "interaction",
            ):
                if str(prov.get(field, "")) != str(csv_row.get(field, "")):
                    errors.append(
                        f"{case_id}: provenance.{field} != cases.csv.{field}"
                    )
            lic_dir = root / "cases" / case_id / "licenses"
            if not lic_dir.is_dir():
                errors.append(f"{case_id}: missing cases/{case_id}/licenses/")
            else:
                disk_lics = sorted(p.name for p in lic_dir.iterdir() if p.is_file())
                prov_lics = sorted(prov.get("licenses", [])) if isinstance(prov.get("licenses"), list) else []
                if disk_lics != prov_lics:
                    errors.append(f"{case_id}: licenses/ files {disk_lics} != provenance.licenses {prov_lics}")
                lic_sources = prov.get("license_sources") if isinstance(prov.get("license_sources"), dict) else {}
                for lname in disk_lics:
                    lpath = lic_dir / lname
                    if lpath.stat().st_size == 0:
                        errors.append(f"{case_id}: empty license file cases/{case_id}/licenses/{lname}")
                    if lname in lic_sources and _sha256_file(lpath) != lic_sources[lname].get("sha256"):
                        errors.append(f"{case_id}: license file {lname} sha256 mismatch with provenance.json")

        patch_path = root / "private" / case_id / "reference.patch"
        if not patch_path.is_file():
            errors.append(f"{case_id}: missing private/{case_id}/reference.patch")
        else:
            try:
                touched = vm_eval.validate_patch_text(patch_path.read_text(encoding="utf-8"))
                if not touched:
                    errors.append(f"{case_id}: empty private/{case_id}/reference.patch")
            except ValueError as exc:
                errors.append(f"{case_id}: invalid reference.patch: {exc}")

        if (root / "vm" / "verify" / f"{case_id}.sh").is_file():
            verifiable_cases.append(case_id)
        else:
            errors.append(f"{case_id}: missing real-env verifier vm/verify/{case_id}.sh")

    readme_path = root / "README.md"
    if readme_path.is_file():
        readme_rows = {}
        for line in readme_path.read_text(encoding="utf-8").splitlines():
            m = README_ROW_RE.match(line.strip())
            if m:
                readme_rows[m.group(1)] = {
                    "coarse": m.group(2),
                    "fine": m.group(3),
                    "title": m.group(4).strip(),
                    "repo": m.group(5).strip(),
                    "category": m.group(6).strip(),
                    "task_type": m.group(7).strip(),
                    "fidelity": m.group(8).strip(),
                    "engine": m.group(9).strip(),
                }
        if readme_rows and set(readme_rows) != set(csv_cases):
            errors.append("README.md case table set does not match cases.csv")
        for cid, rrow in readme_rows.items():
            if cid not in csv_cases or cid not in manifests_by_id or cid not in recipes:
                continue
            csv_row = csv_cases[cid]
            if rrow["coarse"] != f"cases/{cid}/ISSUE_COARSE.md" or rrow["fine"] != f"cases/{cid}/ISSUE_FINE.md":
                errors.append(f"{cid}: README.md issue links mismatch")
            if rrow["title"] != csv_row["title"]:
                errors.append(f"{cid}: README.md title != cases.csv title")
            if rrow["repo"] != csv_row["upstream_repo"]:
                errors.append(f"{cid}: README.md repo != cases.csv upstream_repo")
            if rrow["category"] != csv_row["category"]:
                errors.append(f"{cid}: README.md category != cases.csv category")
            if rrow["task_type"] != README_TASK_MAP.get(csv_row["task_type"]):
                errors.append(f"{cid}: README.md task_type != cases.csv task_type")
            if rrow["fidelity"] != README_FIDELITY_MAP.get(manifests_by_id[cid].get("vm_fidelity")):
                errors.append(f"{cid}: README.md vm_fidelity != manifest.json vm_fidelity")
            if rrow["engine"] != recipes[cid].get("engine"):
                errors.append(f"{cid}: README.md engine != recipes.json engine")

    if legacy_schema_cases:
        warnings.append(
            f"{len(legacy_schema_cases)}/{len(recipes)} released result.json files use legacy schema "
            "(missing v2 fields such as backend/rootfs_file/boot_script_sha256); re-run with current vm_build.py on Linux host to unify."
        )

    tier_counts = Counter()
    for cid, row in csv_cases.items():
        tier, _, _ = classify_os_tier(cid, row["platform"], row["upstream_repo"])
        tier_counts[tier] += 1

    return {
        "total_benchmark_cases": len(csv_cases),
        "snapshot_case_count": len(snap_by_id),
        "released_build_count": len(recipes),
        "result_schema_v2_count": len(v2_schema_cases),
        "result_schema_legacy_count": len(legacy_schema_cases),
        "legacy_schema_cases": legacy_schema_cases,
        "linux_mismatched_released_count": len(linux_mismatched_released),
        "linux_mismatched_released": linux_mismatched_released,
        "real_env_verified_recipes": verifiable_cases,
        "os_tier_counts": dict(sorted(tier_counts.items())),
        "errors": errors,
        "warnings": warnings,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--json", action="store_true", help="Emit full audit report as JSON")
    parser.add_argument(
        "--strict",
        action="store_true",
        help="Fail on warnings (such as legacy result.json schema) in addition to errors",
    )
    args = parser.parse_args()
    report = audit(ROOT)
    if args.json:
        print(json.dumps(report, indent=2, ensure_ascii=False))
    else:
        print(
            f"Benchmark cases: {report['total_benchmark_cases']} | "
            f"Snapshot entries: {report['snapshot_case_count']} | "
            f"Released guest builds: {report['released_build_count']} | "
            f"Real-env verifier scripts: {len(report['real_env_verified_recipes'])}"
        )
        print(
            f"result.json schema: {report['result_schema_v2_count']} v2, "
            f"{report['result_schema_legacy_count']} legacy"
        )
        print(
            f"OS tier distribution ({report['total_benchmark_cases']} cases): {report['os_tier_counts']}"
        )
        print(
            f"Released builds with non-Linux target OS caveat: {report['linux_mismatched_released_count']}"
        )
        for warning in report["warnings"]:
            print(f"WARNING: {warning}")
        for error in report["errors"]:
            print(f"ERROR: {error}", file=sys.stderr)
    if report["errors"] or (args.strict and report["warnings"]):
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
