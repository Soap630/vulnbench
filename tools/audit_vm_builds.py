"""Audit VM build manifests, result schemas, and the 100-case real-env benchmark inventory."""

import argparse
import csv
import json
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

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

    for case_id in sorted(recipes):
        case_dir = root / "cases" / case_id / "vm"
        manifest_path = case_dir / "manifest.json"
        result_path = case_dir / "result.json"
        bundle_path = case_dir / "bundle.json"
        if not manifest_path.is_file() or not result_path.is_file() or not bundle_path.is_file():
            errors.append(f"{case_id}: missing vm metadata file(s) under {case_dir}")
            continue

        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        result = json.loads(result_path.read_text(encoding="utf-8"))
        csv_row = csv_cases.get(case_id)
        if csv_row is None:
            errors.append(f"{case_id}: present in recipes.json but missing from cases.csv")
            continue

        if manifest.get("fixed_commit") != csv_row["fixed_commit"]:
            errors.append(
                f"{case_id}: manifest fixed_commit {manifest.get('fixed_commit')} != cases.csv {csv_row['fixed_commit']}"
            )
        if result.get("fixed_commit") != csv_row["fixed_commit"]:
            errors.append(
                f"{case_id}: result fixed_commit {result.get('fixed_commit')} != cases.csv {csv_row['fixed_commit']}"
            )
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
        for issue_name in ("ISSUE_COARSE.md", "ISSUE_FINE.md"):
            issue_file = root / "cases" / case_id / issue_name
            if not issue_file.is_file() or not issue_file.read_text(encoding="utf-8").strip():
                errors.append(f"{case_id}: missing or empty cases/{case_id}/{issue_name}")

        if (root / "vm" / "verify" / f"{case_id}.sh").is_file():
            verifiable_cases.append(case_id)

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
