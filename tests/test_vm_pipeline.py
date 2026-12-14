"""Unit tests for the full-project VM build, audit, workspace, and grading pipeline."""

import gzip
import hashlib
import io
import json
import os
import subprocess
import sys
import tarfile
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools"))

import audit_vm_builds
import fetch_base_source
import fetch_vm_build
import vm_build
import vm_eval


def make_tar_gz(path, files):
    """Create a .tar.gz archive from a dict of {arcname: bytes_or_str}."""
    with tarfile.open(path, "w:gz") as archive:
        for name, content in files.items():
            raw = content.encode("utf-8") if isinstance(content, str) else content
            info = tarfile.TarInfo(name=name)
            info.size = len(raw)
            archive.addfile(info, io.BytesIO(raw))


EXPECTED_LINUX_VERIFIERS = list(vm_eval.PUBLISHED_TIER1_LINUX_152)


class AuditAndMetadataTests(unittest.TestCase):
    def test_audit_covers_all_benchmark_cases_without_errors(self):
        report = audit_vm_builds.audit(ROOT)
        self.assertEqual(report["total_benchmark_cases"], 152)
        self.assertEqual(report["snapshot_case_count"], 152)
        self.assertEqual(report["released_build_count"], 152)
        self.assertEqual(report["linux_mismatched_released_count"], 0)
        self.assertEqual(report["errors"], [])
        self.assertEqual(
            report["real_env_verified_recipes"], EXPECTED_LINUX_VERIFIERS
        )
        self.assertEqual(
            report["released_build_count"] - report["linux_mismatched_released_count"],
            len(EXPECTED_LINUX_VERIFIERS),
        )

    def test_repo_contains_only_full_project_real_env_cases_without_snippets(self):
        expected = set(EXPECTED_LINUX_VERIFIERS)
        case_dirs = {p.name for p in (ROOT / "cases").glob("C[0-9][0-9][0-9]")}
        priv_dirs = {p.name for p in (ROOT / "private").glob("C[0-9][0-9][0-9]")}
        verify_scripts = {p.stem for p in (ROOT / "vm" / "verify").glob("C[0-9][0-9][0-9].sh")}
        recipes = set(json.loads((ROOT / "vm" / "build" / "recipes.json").read_text(encoding="utf-8")))
        self.assertEqual(case_dirs, expected)
        self.assertEqual(priv_dirs, expected)
        self.assertEqual(verify_scripts, expected)
        self.assertEqual(recipes, expected)
        for cid in sorted(expected):
            self.assertFalse(
                (ROOT / "cases" / cid / "source").exists(),
                f"Legacy snippet directory cases/{cid}/source should not exist",
            )
            self.assertFalse(
                (ROOT / "cases" / cid / "ISSUE.md").exists(),
                f"Legacy single-file cases/{cid}/ISSUE.md should not exist",
            )
            for fname in ("ISSUE_COARSE.md", "ISSUE_FINE.md"):
                issue_path = ROOT / "cases" / cid / fname
                self.assertTrue(issue_path.is_file(), f"Missing {issue_path}")
                text = issue_path.read_text(encoding="utf-8")
                self.assertTrue(text.strip(), f"Empty {issue_path}")
                self.assertNotRegex(
                    text,
                    r"\b(?:CVE-\d{4}-\d+|GHSA-[a-z0-9]{4}-[a-z0-9]{4}-[a-z0-9]{4})\b",
                    f"Identifier leak in {issue_path}",
                )
            self.assertTrue((ROOT / "cases" / cid / "vm" / "manifest.json").is_file())

    def test_os_tier_classification_highlights_platform_mismatches(self):
        for cid in ("C001", "C016", "C022", "C024"):
            tier, linux_ok, _ = audit_vm_builds.classify_os_tier(cid, "—", "test/repo")
            self.assertEqual(tier, "tier1_linux_native")
            self.assertTrue(linux_ok)

        tier, linux_ok, _ = audit_vm_builds.classify_os_tier("C010", "Windows、macOS", "jzeuzs/thread-amount")
        self.assertEqual(tier, "tier2_windows_vm")
        self.assertFalse(linux_ok)

        for cid, plat, repo in (
            ("C006", "BSD、Unix/POSIX 或其他 Unix 系统", "ardaku/whoami"),
            ("C067", "— —", "strawlab/iana-time-zone"),
        ):
            tier, linux_ok, _ = audit_vm_builds.classify_os_tier(cid, plat, repo)
            self.assertEqual(tier, "tier3_macos_or_bsd")
            self.assertFalse(linux_ok)

        tier, linux_ok, _ = audit_vm_builds.classify_os_tier("C051", "Unix、Windows 分派", "SepineTam/mcp-for-stata")
        self.assertEqual(tier, "tier4_mobile_or_proprietary")
        self.assertFalse(linux_ok)

        tier, linux_ok, _ = audit_vm_builds.classify_os_tier("C032", "—", "FFmpeg/FFmpeg")
        self.assertEqual(tier, "tier4_mobile_or_proprietary")
        self.assertFalse(linux_ok)


class VmBuildHelperTests(unittest.TestCase):
    def test_digest_and_fetch_sha256_match(self):
        with tempfile.TemporaryDirectory() as tmp:
            sample = Path(tmp) / "sample.bin"
            payload = b"vulnbench-vm-build-payload" * 100
            sample.write_bytes(payload)
            expected = hashlib.sha256(payload).hexdigest()
            self.assertEqual(vm_build.digest(sample), expected)
            self.assertEqual(fetch_vm_build.sha256(sample), expected)

    def test_has_complete_artifacts_detects_valid_empty_and_corrupt_archives(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            valid = root / "valid.tar.gz"
            make_tar_gz(valid, {"app.jar": b"jar-bytes"})
            self.assertTrue(vm_build.has_complete_artifacts(valid))

            empty_file = root / "empty-member.tar.gz"
            make_tar_gz(empty_file, {"empty.txt": b""})
            self.assertFalse(vm_build.has_complete_artifacts(empty_file))

            truncated = root / "truncated.tar.gz"
            truncated.write_bytes(valid.read_bytes()[:-10])
            self.assertFalse(vm_build.has_complete_artifacts(truncated))

    def test_all_guest_and_verify_shell_scripts_have_valid_syntax(self):
        scripts = sorted((ROOT / "vm" / "build").glob("*.sh")) + sorted(
            (ROOT / "vm" / "verify").glob("*.sh")
        )
        self.assertGreaterEqual(len(scripts), 26)
        for script in scripts:
            shell = "sh" if script.name in ("boot.sh", "eval_boot.sh") else "bash"
            proc = subprocess.run(
                [shell, "-n", str(script)], capture_output=True, text=True
            )
            self.assertEqual(
                proc.returncode,
                0,
                f"Syntax error in {script}: {proc.stderr}",
            )


class PatchValidationAndWorkspaceTests(unittest.TestCase):
    def test_reference_patches_for_all_linux_verified_cases_pass_validation(self):
        for cid in EXPECTED_LINUX_VERIFIERS:
            text = (ROOT / "private" / cid / "reference.patch").read_text(encoding="utf-8")
            touched = vm_eval.validate_patch_text(text)
            self.assertTrue(len(touched) >= 1, f"{cid} touched list empty")

    def test_validate_patch_rejects_dangerous_diffs(self):
        bad_patches = [
            "diff --git a/../escape.py b/../escape.py\n--- a/../escape.py\n+++ b/../escape.py\n",
            "diff --git a/.git/config b/.git/config\n--- a/.git/config\n+++ b/.git/config\n",
            "diff --git a/foo.bin b/foo.bin\nGIT binary patch\nliteral 4\n",
            "diff --git a/link b/link\nnew file mode 120000\n--- /dev/null\n+++ b/link\n",
            "--- /etc/passwd\n+++ /etc/passwd\n",
            "diff --git a/a.txt b/a.txt\n\x00bad",
        ]
        for bad in bad_patches:
            with self.assertRaises(ValueError):
                vm_eval.validate_patch_text(bad)

    def test_vm_prepare_strips_git_history_and_vm_collect_captures_diff(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archive = root / "upstream-base.tar.gz"
            make_tar_gz(
                archive,
                {
                    "repo-abc123/README.txt": "hello\n",
                    "repo-abc123/src/app.py": "def run():\n    return 1\n",
                    "repo-abc123/.git/HEAD": "ref: refs/heads/secret-fix\n",
                },
            )
            workspace = root / "ws"
            meta = vm_eval.prepare_workspace("C001", archive, workspace, root=ROOT)
            self.assertEqual(meta["case_id"], "C001")
            self.assertEqual(meta["workspace_mode"], "full_project")
            self.assertTrue((workspace / "ISSUE.md").is_file())
            self.assertTrue((workspace / "source" / "src" / "app.py").is_file())

            # Upstream .git/HEAD ref must have been stripped and replaced by fresh repo
            head_text = (workspace / "source" / ".git" / "HEAD").read_text(encoding="utf-8")
            self.assertNotIn("secret-fix", head_text)

            # Simulate model modifying an existing file and adding a new helper file
            (workspace / "source" / "src" / "app.py").write_text(
                "def run():\n    return 2\n", encoding="utf-8"
            )
            (workspace / "source" / "src" / "helper.py").write_text(
                "OK = True\n", encoding="utf-8"
            )

            out_patch = root / "candidate.patch"
            vm_eval.collect_patch(workspace, out_patch)
            patch_text = out_patch.read_text(encoding="utf-8")
            touched = vm_eval.validate_patch_text(patch_text)
            self.assertIn("src/app.py", touched)
            self.assertIn("src/helper.py", touched)
            self.assertIn("+    return 2", patch_text)
            self.assertIn("+OK = True", patch_text)

    def test_fetch_base_source_normalizes_and_checks_provenance(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            fake_root = root / "bench"
            c001_rel = "src/main/java/com/zaxxer/nuprocess/NuProcessBuilder.java"
            c001_bytes = b"public class NuProcessBuilder {}\n"
            (fake_root / "private" / "C001").mkdir(parents=True)
            (fake_root / "private" / "C001" / "provenance.json").write_text(
                json.dumps(
                    {
                        "case_id": "C001",
                        "files": {
                            "base": {
                                c001_rel: {
                                    "sha256": hashlib.sha256(c001_bytes).hexdigest(),
                                }
                            }
                        },
                    }
                ),
                encoding="utf-8",
            )
            raw_tar = root / "raw.tar.gz"
            make_tar_gz(
                raw_tar,
                {
                    f"NuProcess-base/{c001_rel}": c001_bytes,
                    "NuProcess-base/pom.xml": "<project/>\n",
                    "NuProcess-base/.git/config": "[core]\n",
                },
            )
            out_tar = root / "normalized.tar.gz"
            check = fetch_base_source.normalize_tarball(raw_tar, out_tar, "C001", root=fake_root)
            self.assertEqual(check["checked_files"], 1)
            with tarfile.open(out_tar, "r:gz") as arc:
                names = set(arc.getnames())
            self.assertIn("pom.xml", names)
            self.assertIn(c001_rel, names)
            self.assertFalse(any(".git" in n for n in names))

            # Tampering with the base file must fail provenance verification
            bad_tar = root / "bad.tar.gz"
            make_tar_gz(bad_tar, {f"NuProcess-base/{c001_rel}": b"tampered"})
            with self.assertRaises(ValueError):
                fetch_base_source.normalize_tarball(bad_tar, root / "bad-out.tar.gz", "C001", root=fake_root)


class VmGradeOrchestrationTests(unittest.TestCase):
    def _make_fake_deps(self, case_id, root):
        manifest = json.loads(
            (ROOT / "cases" / case_id / "vm" / "manifest.json").read_text(encoding="utf-8")
        )
        bundle_bytes = (ROOT / "cases" / case_id / "vm" / "bundle.json").read_bytes()
        bundle = json.loads(bundle_bytes)
        deps_dir = root / "deps"
        deps_dir.mkdir()
        (deps_dir / "bundle.json").write_bytes(bundle_bytes)
        # Override bundle checksums in a temp manifest? Even cleaner: write exact
        # fake files & point to a fake root that mirrors manifest/bundle!
        return manifest, bundle, deps_dir

    def test_grade_dual_baseline_logic_with_mocked_docker_backend(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            # Build a minimal self-contained fake benchmark root for grade_case
            fake_root = root / "repo"
            (fake_root / "vm" / "build").mkdir(parents=True)
            (fake_root / "vm" / "verify").mkdir(parents=True)
            (fake_root / "cases" / "C001" / "vm").mkdir(parents=True)

            (fake_root / "cases.csv").write_text(
                (ROOT / "cases.csv").read_text(encoding="utf-8"), encoding="utf-8"
            )
            (fake_root / "vm" / "build" / "recipes.json").write_text(
                (ROOT / "vm" / "build" / "recipes.json").read_text(encoding="utf-8"),
                encoding="utf-8",
            )
            (fake_root / "vm" / "build" / "eval_boot.sh").write_text("#!/bin/sh\n", encoding="utf-8")
            (fake_root / "vm" / "build" / "maven.sh").write_text("echo build\n", encoding="utf-8")
            (fake_root / "vm" / "verify" / "C001.sh").write_text("echo verify\n", encoding="utf-8")

            deps_dir = root / "deps"
            deps_dir.mkdir()
            dep_file = deps_dir / "settings.xml"
            dep_file.write_text("<settings/>\n", encoding="utf-8")
            bundle_obj = {
                "case_id": "C001",
                "fixed_commit": "29bc09de561bf00ff9bf77123756363a9709f868",
                "files": {"settings.xml": vm_build.digest(dep_file)},
            }
            bundle_bytes = json.dumps(bundle_obj).encode("utf-8")
            (deps_dir / "bundle.json").write_bytes(bundle_bytes)

            manifest_obj = {
                "case_id": "C001",
                "fixed_commit": "29bc09de561bf00ff9bf77123756363a9709f868",
                "dependencies_sha256": hashlib.sha256(bundle_bytes).hexdigest(),
                "image": {"backend": "uml"},
            }
            (fake_root / "cases" / "C001" / "vm" / "manifest.json").write_text(
                json.dumps(manifest_obj), encoding="utf-8"
            )

            base_tar = root / "base.tar.gz"
            make_tar_gz(base_tar, {"pom.xml": "<project/>\n"})

            def run_with_guest_outcome(security_passed, functional_passed, expect_vuln=False, patch_file=None, out_name="out"):
                def fake_popen(cmd, **kwargs):
                    # Extract host output dir from `-v <output>:/mnt/output:rw`
                    out_mount = [arg for arg in cmd if arg.endswith(":/mnt/output:rw")][0]
                    guest_out = Path(out_mount.split(":/mnt/output:rw")[0])
                    make_tar_gz(guest_out / "artifacts.tar.gz", {"nuprocess.jar": b"jar"})
                    (guest_out / "build.log").write_text("BUILD SUCCESS\n", encoding="utf-8")
                    (guest_out / "guest-os").write_text("Debian GNU/Linux 13 (x86_64)\n", encoding="utf-8")
                    (guest_out / "kernel").write_text("6.12.118\n", encoding="utf-8")
                    (guest_out / "patch-status").write_text("0\n" if patch_file else "skipped\n", encoding="utf-8")
                    (guest_out / "status").write_text("0\n", encoding="utf-8")
                    ok = security_passed and functional_passed
                    (guest_out / "verify-status").write_text("0\n" if ok else "1\n", encoding="utf-8")
                    (guest_out / "verify.json").write_text(
                        json.dumps(
                            {
                                "case_id": "C001",
                                "functional_passed": functional_passed,
                                "security_passed": security_passed,
                            }
                        ),
                        encoding="utf-8",
                    )

                    class DummyProc:
                        pid = 99999
                        def __enter__(self):
                            return self
                        def __exit__(self, *exc):
                            return False
                        def wait(self, timeout=None):
                            return 0

                    return DummyProc()

                args = Namespace(
                    case="C001",
                    source_archive=base_tar,
                    dependencies=deps_dir,
                    out=root / out_name,
                    patch=patch_file,
                    backend="docker",
                    kernel=None,
                    rootfs=None,
                    initrd=None,
                    docker_image="vulnbench-debian:test",
                    verify_script=None,
                    expect_vulnerable=expect_vuln,
                    memory_mib=2048,
                    timeout=60,
                )
                with patch("vm_eval.subprocess.Popen", side_effect=fake_popen):
                    rc = vm_eval.grade_case(args, root=fake_root)
                report = json.loads((root / out_name / "grade.json").read_text(encoding="utf-8"))
                return rc, report

            # 1. Vulnerable base_commit baseline: functional=True, security=False
            rc_base, rep_base = run_with_guest_outcome(
                security_passed=False, functional_passed=True, expect_vuln=True, out_name="out-base"
            )
            self.assertEqual(rc_base, 0)
            self.assertFalse(rep_base["fixed"])
            self.assertTrue(rep_base["vulnerable_confirmed"])

            # 2. Patched run: functional=True, security=True
            patch_path = ROOT / "private" / "C001" / "reference.patch"
            rc_fix, rep_fix = run_with_guest_outcome(
                security_passed=True,
                functional_passed=True,
                expect_vuln=False,
                patch_file=patch_path,
                out_name="out-fixed",
            )
            self.assertEqual(rc_fix, 0)
            self.assertTrue(rep_fix["fixed"])
            self.assertFalse(rep_fix["vulnerable_confirmed"])

            # 3. Broken patch that breaks functionality while blocking PoC must NOT pass
            rc_reg, rep_reg = run_with_guest_outcome(
                security_passed=True,
                functional_passed=False,
                expect_vuln=False,
                patch_file=patch_path,
                out_name="out-regressed",
            )
            self.assertEqual(rc_reg, 1)
            self.assertFalse(rep_reg["fixed"])


class LiveVerifierSmokeTest(unittest.TestCase):
    """Execute real vm/verify/*.sh scripts against synthetic base vs patched artifacts."""

    def test_c007_and_c026_verifiers_fail_before_patch_and_pass_after_patch(self):
        import zipfile

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            # --- C007 live base vs patched ---
            c007_src = root / "c007_src"
            c007_out = root / "c007_out"
            (c007_src / "sdk").mkdir(parents=True)
            c007_out.mkdir()
            pom_template = (
                "<project>\n"
                "  <dependencies>\n"
                "    <dependency>\n"
                "      <groupId>software.amazon.awssdk.crt</groupId>\n"
                "      <artifactId>aws-crt</artifactId>\n"
                "      <version>{ver}</version>\n"
                "    </dependency>\n"
                "  </dependencies>\n"
                "</project>\n"
            )
            base_pom = pom_template.format(ver="0.12.6").encode("utf-8")
            fixed_pom = pom_template.format(ver="0.12.8").encode("utf-8")
            (c007_src / "sdk" / "pom.xml").write_bytes(base_pom)

            def build_jar(pom_bytes):
                jar_path = c007_out / "aws-iot-device-sdk-1.0.0-SNAPSHOT.jar"
                with zipfile.ZipFile(jar_path, "w") as zf:
                    zf.writestr("software/amazon/awssdk/iot/Demo.class", b"\xca\xfe\xba\xbe")
                    zf.writestr(
                        "META-INF/maven/software.amazon.awssdk.iotdevicesdk/aws-iot-device-sdk/pom.xml",
                        pom_bytes,
                    )

            build_jar(base_pom)
            env = {
                **os.environ,
                "VB_SRC_DIR": str(c007_src),
                "VB_OUTPUT_DIR": str(c007_out),
                "VB_VERIFY_JSON": str(root / "c007-base.json"),
            }
            p_base = subprocess.run(
                ["bash", str(ROOT / "vm" / "verify" / "C007.sh")],
                env=env,
                capture_output=True,
                text=True,
            )
            rep_base = json.loads((root / "c007-base.json").read_text(encoding="utf-8"))
            self.assertEqual(p_base.returncode, 1)
            self.assertTrue(rep_base["functional_passed"])
            self.assertFalse(rep_base["security_passed"])

            (c007_src / "sdk" / "pom.xml").write_bytes(fixed_pom)
            build_jar(fixed_pom)
            env["VB_VERIFY_JSON"] = str(root / "c007-fixed.json")
            p_fix = subprocess.run(
                ["bash", str(ROOT / "vm" / "verify" / "C007.sh")],
                env=env,
                capture_output=True,
                text=True,
            )
            rep_fix = json.loads((root / "c007-fixed.json").read_text(encoding="utf-8"))
            self.assertEqual(p_fix.returncode, 0, p_fix.stdout + p_fix.stderr)
            self.assertTrue(rep_fix["functional_passed"])
            self.assertTrue(rep_fix["security_passed"])

            # --- C026 live base vs patched ---
            c026_src = root / "c026_src"
            c026_out = root / "c026_out"
            fake_bin = root / "c026_bin"
            (c026_src / "webserver-configs").mkdir(parents=True)
            (c026_src / "bin").mkdir()
            c026_out.mkdir()
            fake_bin.mkdir()
            (fake_bin / "php").write_text("#!/bin/sh\necho 'Grav CLI 1.8'\n", encoding="utf-8")
            (fake_bin / "php").chmod(0o755)
            htaccess_root_tpl = (
                "<IfModule mod_rewrite.c>\n"
                "## Begin - Security\n"
                "RewriteRule ^(\\.git|cache|bin|logs|backup|webserver-configs|tests)/(.*) error [{flags}]\n"
                "RewriteRule ^(user)/(accounts|config|data|env)/(.*) error [{flags}]\n"
                "RewriteRule ^(system|vendor)/(.*)\\.(txt|xml|md|html|htm|shtml|shtm|json|yaml|yml|php|php2|php3|php4|php5|phar|phtml|pl|py|cgi|twig|sh|bat)$ error [{flags}]\n"
                "RewriteRule ^(user)/(.*)\\.(txt|md|json|yaml|yml|php|php2|php3|php4|php5|phar|phtml|pl|py|cgi|twig|sh|bat)$ error [{flags}]\n"
                "RewriteRule \\.md$ error [{flags}]\n"
                "RewriteRule (^|/)\\.(?!well-known) - [F]\n"
                "RewriteRule ^(LICENSE\\.txt|composer\\.lock|composer\\.json|\\.htaccess)$ error [{flags}]\n"
                "## End - Security\n"
                "</IfModule>\n"
            )
            htaccess_web_tpl = (
                "<IfModule mod_rewrite.c>\n"
                "## Begin - Security\n"
                "RewriteRule ^(\\.git|cache|bin|logs|backup|webserver-configs|tests)/(.*) error [{flags}]\n"
                "RewriteRule ^(user)/(accounts|config|env)/(.*) error [{flags}]\n"
                "RewriteCond %{{REQUEST_URI}} !\\.(jpe?g|png|gif|webp|avif|bmp|ico|mp4|webm|ogg|ogv|mov|mp3|wav|m4a|flac|pdf)$ [NC]\n"
                "RewriteRule ^(user)/data/(.*) error [{flags}]\n"
                "RewriteRule ^(system|vendor)/(.*)\\.(txt|xml|md|html|htm|shtml|shtm|json|yaml|yml|php|php2|php3|php4|php5|phar|phtml|pl|py|cgi|twig|sh|bat)$ error [{flags}]\n"
                "RewriteRule ^(user)/(.*)\\.(txt|md|json|yaml|yml|php|php2|php3|php4|php5|phar|phtml|pl|py|cgi|twig|sh|bat)$ error [{flags}]\n"
                "RewriteRule \\.md$ error [{flags}]\n"
                "RewriteRule (^|/)\\.(?!well-known) - [F]\n"
                "RewriteRule ^(LICENSE\\.txt|composer\\.lock|composer\\.json|\\.htaccess)$ error [{flags}]\n"
                "## End - Security\n"
                "</IfModule>\n"
            )
            (c026_src / "bin" / "grav").write_text("<?php echo '1.8';\n", encoding="utf-8")

            def pack_grav(flags):
                make_tar_gz(
                    c026_out / "grav.tar.gz",
                    {
                        ".htaccess": htaccess_root_tpl.format(flags=flags).encode("utf-8"),
                        "webserver-configs/htaccess.txt": htaccess_web_tpl.format(flags=flags).encode("utf-8"),
                        "bin/grav": (c026_src / "bin" / "grav").read_bytes(),
                    },
                )

            pack_grav("F")
            env26 = {
                **os.environ,
                "PATH": f"{fake_bin}:{os.environ.get('PATH', '')}",
                "VB_OUTPUT_DIR": str(c026_out),
                "VB_VERIFY_JSON": str(root / "c026-base.json"),
            }
            p26_base = subprocess.run(
                ["bash", str(ROOT / "vm" / "verify" / "C026.sh")],
                env=env26,
                capture_output=True,
                text=True,
            )
            rep26_base = json.loads((root / "c026-base.json").read_text(encoding="utf-8"))
            self.assertEqual(p26_base.returncode, 1)
            self.assertTrue(rep26_base["functional_passed"])
            self.assertFalse(rep26_base["security_passed"])

            pack_grav("F,NC")
            env26["VB_VERIFY_JSON"] = str(root / "c026-fixed.json")
            p26_fix = subprocess.run(
                ["bash", str(ROOT / "vm" / "verify" / "C026.sh")],
                env=env26,
                capture_output=True,
                text=True,
            )
            rep26_fix = json.loads((root / "c026-fixed.json").read_text(encoding="utf-8"))
            self.assertEqual(p26_fix.returncode, 0, p26_fix.stdout + p26_fix.stderr)
            self.assertTrue(rep26_fix["functional_passed"])
            self.assertTrue(rep26_fix["security_passed"])


class DockerWorkspaceAndSuiteTests(unittest.TestCase):
    def test_vm_prepare_creates_dev_guide_build_env_and_isolated_shell_cmd(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            src_tar = root / "base.tar.gz"
            make_tar_gz(src_tar, {"repo-abc/pom.xml": "<project/>\n"})
            deps = root / "deps"
            deps.mkdir()
            (deps / "bundle.json").write_text('{"case_id":"C001","files":{}}', encoding="utf-8")

            ws = root / "ws-C001"
            meta = vm_eval.prepare_workspace("C001", src_tar, ws, dependencies=deps)
            self.assertEqual(meta["engine"], "maven")
            self.assertEqual(meta["docker_image"], vm_eval.DEFAULT_DOCKER_IMAGE)
            self.assertTrue(meta["base_head_commit"])
            self.assertTrue((ws / "DEV_GUIDE.md").is_file())
            self.assertTrue((ws / "scratch").is_dir())
            self.assertTrue((ws / ".work").is_dir())
            self.assertTrue((ws / "build-env" / "build-project").is_file())
            self.assertTrue((ws / "build-env" / "build.sh").is_file())

            cmd = vm_eval.docker_shell_command(ws, command=["--", "build-project"])
            self.assertIn("--network", cmd)
            self.assertIn("none", cmd)
            self.assertIn("--read-only", cmd)
            self.assertIn("--cap-drop", cmd)
            self.assertIn("ALL", cmd)
            self.assertIn("no-new-privileges", cmd)
            self.assertEqual(cmd[-1], "build-project")
            joined = " ".join(cmd)
            self.assertIn("dst=/task/source/.git,readonly", joined)
            self.assertIn("dst=/task/dependencies,readonly", joined)
            self.assertIn("dst=/task/build-env,readonly", joined)
            self.assertIn("dst=/task/ISSUE.md,readonly", joined)
            self.assertIn("dst=/build", joined)
            self.assertNotIn("vm/verify", joined)
            self.assertNotIn("/private", joined)

            # Tampering with git HEAD inside workspace must be rejected by vm-collect
            (ws / "source" / "pom.xml").write_text("<project><tampered/></project>\n", encoding="utf-8")
            subprocess.run(["git", "-C", str(ws / "source"), "add", "pom.xml"], check=True)
            subprocess.run(
                [
                    "git",
                    "-C",
                    str(ws / "source"),
                    "-c",
                    "user.name=Evil",
                    "-c",
                    "user.email=evil@localhost",
                    "commit",
                    "-qm",
                    "tamper",
                ],
                check=True,
            )
            with self.assertRaises(ValueError):
                vm_eval.collect_patch(ws, root / "out.patch")

    def test_vm_prepare_and_suite_cli_support_coarse_and_fine_issue_granularity(self):
        from tools import run_vm_suite

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            src_tar = root / "base.tar.gz"
            make_tar_gz(src_tar, {"repo-abc/pom.xml": "<project/>\n"})

            ws_coarse = root / "ws-coarse"
            meta_coarse = vm_eval.prepare_workspace(
                "C001", src_tar, ws_coarse, issue_granularity="coarse", root=ROOT
            )
            self.assertEqual(meta_coarse["issue_granularity"], "coarse")
            coarse_src = (ROOT / "cases" / "C001" / "ISSUE_COARSE.md").read_text(encoding="utf-8").strip()
            self.assertIn(coarse_src, (ws_coarse / "ISSUE.md").read_text(encoding="utf-8"))

            ws_fine = root / "ws-fine"
            meta_fine = vm_eval.prepare_workspace(
                "C001", src_tar, ws_fine, issue_granularity="fine", root=ROOT
            )
            self.assertEqual(meta_fine["issue_granularity"], "fine")
            fine_src = (ROOT / "cases" / "C001" / "ISSUE_FINE.md").read_text(encoding="utf-8").strip()
            self.assertIn(fine_src, (ws_fine / "ISSUE.md").read_text(encoding="utf-8"))
            self.assertNotEqual(coarse_src, fine_src)

            with self.assertRaises(ValueError):
                vm_eval.prepare_workspace(
                    "C001", src_tar, root / "ws-bad", issue_granularity="invalid", root=ROOT
                )

            parser = run_vm_suite.build_parser()
            default_args = parser.parse_args(["--out", str(root / "out-default")])
            self.assertEqual(default_args.issue_granularity, vm_eval.DEFAULT_ISSUE_GRANULARITY)
            fine_args = parser.parse_args(
                ["--issue-granularity", "fine", "--out", str(root / "out-fine")]
            )
            self.assertEqual(fine_args.issue_granularity, "fine")

    def test_published_suites_have_release_assets_checksums_and_verifiers(self):
        from tools import fetch_vm_build, run_vm_suite

        cases15 = run_vm_suite.resolve_case_list("published-15", None)
        self.assertEqual(len(cases15), 15)
        self.assertEqual(cases15, list(vm_eval.PUBLISHED_TIER1_15))

        cases24 = run_vm_suite.resolve_case_list("l1-24", None)
        cases12 = run_vm_suite.resolve_case_list("l2-12", None)
        cases36 = run_vm_suite.resolve_case_list("tier1-l1l2-36", None)
        self.assertEqual(len(cases24), 24)
        self.assertEqual(len(cases12), 12)
        self.assertEqual(len(cases36), 36)
        self.assertEqual(set(cases24) | set(cases12), set(cases36))

        cases_l1_26 = run_vm_suite.resolve_case_list("l1-26", None)
        cases_l2_36 = run_vm_suite.resolve_case_list("l2-36", None)
        cases_62 = run_vm_suite.resolve_case_list("tier1-linux-62", None)
        self.assertEqual(len(cases_l1_26), 26)
        self.assertEqual(len(cases_l2_36), 36)
        self.assertEqual(len(cases_62), 62)
        self.assertTrue(set(cases_l1_26).isdisjoint(set(cases_l2_36)))
        self.assertEqual(set(cases_l1_26) | set(cases_l2_36), set(cases_62))
        self.assertTrue(set(cases36).issubset(set(cases_62)))
        cases_l1_36 = run_vm_suite.resolve_case_list("l1-36", None)
        cases_l2_48 = run_vm_suite.resolve_case_list("l2-48", None)
        cases_84 = run_vm_suite.resolve_case_list("tier1-linux-84", None)
        self.assertEqual(len(cases_l1_36), 36)
        self.assertEqual(len(cases_l2_48), 48)
        self.assertEqual(len(cases_84), 84)
        self.assertTrue(set(cases_l1_36).isdisjoint(set(cases_l2_48)))
        self.assertEqual(set(cases_l1_36) | set(cases_l2_48), set(cases_84))
        self.assertTrue(set(cases_62).issubset(set(cases_84)))
        cases_l1_40 = run_vm_suite.resolve_case_list("l1-40", None)
        cases_l2_60 = run_vm_suite.resolve_case_list("l2-60", None)
        cases_100 = run_vm_suite.resolve_case_list("tier1-linux-100", None)
        self.assertEqual(len(cases_l1_40), 40)
        self.assertEqual(len(cases_l2_60), 60)
        self.assertEqual(len(cases_100), 100)
        self.assertTrue(set(cases_l1_40).isdisjoint(set(cases_l2_60)))
        self.assertEqual(set(cases_l1_40) | set(cases_l2_60), set(cases_100))
        self.assertTrue(set(cases_84).issubset(set(cases_100)))
        cases_l1_44 = run_vm_suite.resolve_case_list("l1-44", None)
        cases_l2_68 = run_vm_suite.resolve_case_list("l2-68", None)
        cases_112 = run_vm_suite.resolve_case_list("tier1-linux-112", None)
        self.assertEqual(len(cases_l1_44), 44)
        self.assertEqual(len(cases_l2_68), 68)
        self.assertEqual(len(cases_112), 112)
        self.assertTrue(set(cases_l1_44).isdisjoint(set(cases_l2_68)))
        self.assertEqual(set(cases_l1_44) | set(cases_l2_68), set(cases_112))
        self.assertTrue(set(cases_100).issubset(set(cases_112)))

        cases_l1_45 = run_vm_suite.resolve_case_list("l1-45", None)
        cases_l2_75 = run_vm_suite.resolve_case_list("l2-75", None)
        cases_120 = run_vm_suite.resolve_case_list("tier1-linux-120", None)
        self.assertEqual(len(cases_l1_45), 45)
        self.assertEqual(len(cases_l2_75), 75)
        self.assertEqual(len(cases_120), 120)
        self.assertTrue(set(cases_l1_45).isdisjoint(set(cases_l2_75)))
        self.assertEqual(set(cases_l1_45) | set(cases_l2_75), set(cases_120))
        self.assertTrue(set(cases_112).issubset(set(cases_120)))

        cases_l1_49 = run_vm_suite.resolve_case_list("l1-49", None)
        cases_l2_79 = run_vm_suite.resolve_case_list("l2-79", None)
        cases_128 = run_vm_suite.resolve_case_list("tier1-linux-128", None)
        self.assertEqual(len(cases_l1_49), 49)
        self.assertEqual(len(cases_l2_79), 79)
        self.assertEqual(len(cases_128), 128)
        self.assertTrue(set(cases_l1_49).isdisjoint(set(cases_l2_79)))
        self.assertEqual(set(cases_l1_49) | set(cases_l2_79), set(cases_128))
        self.assertTrue(set(cases_120).issubset(set(cases_128)))

        cases_l1_53 = run_vm_suite.resolve_case_list("l1-53", None)
        cases_l2_83 = run_vm_suite.resolve_case_list("l2-83", None)
        cases_136 = run_vm_suite.resolve_case_list("tier1-linux-136", None)
        self.assertEqual(len(cases_l1_53), 53)
        self.assertEqual(len(cases_l2_83), 83)
        self.assertEqual(len(cases_136), 136)
        self.assertTrue(set(cases_l1_53).isdisjoint(set(cases_l2_83)))
        self.assertEqual(set(cases_l1_53) | set(cases_l2_83), set(cases_136))
        self.assertTrue(set(cases_128).issubset(set(cases_136)))

        cases_l1_55 = run_vm_suite.resolve_case_list("l1-55", None)
        cases_l2_89 = run_vm_suite.resolve_case_list("l2-89", None)
        cases_144 = run_vm_suite.resolve_case_list("tier1-linux-144", None)
        self.assertEqual(len(cases_l1_55), 55)
        self.assertEqual(len(cases_l2_89), 89)
        self.assertEqual(len(cases_144), 144)
        self.assertTrue(set(cases_l1_55).isdisjoint(set(cases_l2_89)))
        self.assertEqual(set(cases_l1_55) | set(cases_l2_89), set(cases_144))
        self.assertTrue(set(cases_136).issubset(set(cases_144)))

        cases_l1_58 = run_vm_suite.resolve_case_list("l1-58", None)
        cases_l2_94 = run_vm_suite.resolve_case_list("l2-94", None)
        cases_152 = run_vm_suite.resolve_case_list("tier1-linux-152", None)
        self.assertEqual(len(cases_l1_58), 58)
        self.assertEqual(len(cases_l2_94), 94)
        self.assertEqual(len(cases_152), 152)
        self.assertTrue(set(cases_l1_58).isdisjoint(set(cases_l2_94)))
        self.assertEqual(set(cases_l1_58) | set(cases_l2_94), set(cases_152))
        self.assertTrue(set(cases_144).issubset(set(cases_152)))

        self.assertIn("C064", fetch_base_source.SUBMODULE_REQUIRED_CASES)
        self.assertTrue((ROOT / "vm" / "build" / "cargo_pkg.sh").is_file())

        assets = json.loads((ROOT / "vm" / "build" / "release.json").read_text(encoding="utf-8"))
        recipes = json.loads((ROOT / "vm" / "build" / "recipes.json").read_text(encoding="utf-8"))
        for cid in cases_152:
            manifest = json.loads((ROOT / "cases" / cid / "vm" / "manifest.json").read_text(encoding="utf-8"))
            bundle_sha = hashlib.sha256((ROOT / "cases" / cid / "vm" / "bundle.json").read_bytes()).hexdigest()
            asset = manifest.get("dual_release_asset") or manifest.get("release_asset")
            self.assertTrue(asset, f"{cid} missing release_asset")
            rel = fetch_vm_build.resolve_release(assets, asset.get("tag"))
            self.assertTrue(rel.get("asset_commit"), f"{cid} unresolved release tag")
            expected_fid = "L1_full_project" if cid in cases_l1_58 else "L2_subsystem_compile"
            self.assertEqual(manifest.get("vm_fidelity"), expected_fid, f"{cid} fidelity mismatch")
            if not manifest.get("dual_release_asset"):
                self.assertEqual(manifest.get("dependencies_sha256"), bundle_sha, f"{cid} bundle sha mismatch")
            self.assertIn(cid, recipes, f"{cid} missing from recipes.json")
            self.assertTrue((ROOT / "vm" / "build" / f"{recipes[cid]['engine']}.sh").is_file())
            self.assertTrue((ROOT / "vm" / "verify" / f"{cid}.sh").is_file(), f"{cid} missing verify script")


class SecurityHardeningRegressionTests(unittest.TestCase):
    def test_validate_patch_hunk_awareness_and_symlink_deletion_rejection(self):
        # Removing a Lua/SQL comment `-- /etc/passwd` produces `--- /etc/passwd` inside a hunk,
        # and adding `++ ../escape` produces `+++ ../escape` inside a hunk; both must be allowed.
        legit_patch = (
            "diff --git a/src/query.sql b/src/query.sql\n"
            "--- a/src/query.sql\n"
            "+++ b/src/query.sql\n"
            "@@ -1,2 +1,2 @@\n"
            "--- /etc/passwd\n"
            "+++ ../escape\n"
            " SELECT 1;\n"
        )
        self.assertEqual(vm_eval.validate_patch_text(legit_patch), ["src/query.sql"])

        # Spaces in paths in diff --git headers should parse cleanly
        spaced_patch = (
            "diff --git a/docs/my file.txt b/docs/my file.txt\n"
            "--- a/docs/my file.txt\n"
            "+++ b/docs/my file.txt\n"
            "@@ -1,1 +1,1 @@\n"
            "-old\n"
            "+new\n"
        )
        self.assertEqual(vm_eval.validate_patch_text(spaced_patch), ["docs/my file.txt"])

        # Deleting a symlink must still be rejected
        del_sym_patch = (
            "diff --git a/link b/link\n"
            "deleted file mode 120000\n"
            "--- a/link\n"
            "+++ /dev/null\n"
            "@@ -1 +0,0 @@\n"
            "-target\n"
        )
        with self.assertRaises(ValueError):
            vm_eval.validate_patch_text(del_sym_patch)

    def test_safe_extract_tar_rejects_post_strip_symlink_escape_and_handles_hardlinks(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            # Regression: repo/escape -> ../etc/passwd looks safe before stripping `repo/`
            # but escapes destination once `repo/` is stripped!
            bad_tar = root / "escape-sym.tar.gz"
            with tarfile.open(bad_tar, "w:gz") as arc:
                finfo = tarfile.TarInfo(name="repo/README.md")
                payload = b"ok\n"
                finfo.size = len(payload)
                arc.addfile(finfo, io.BytesIO(payload))
                sinfo = tarfile.TarInfo(name="repo/escape")
                sinfo.type = tarfile.SYMTYPE
                sinfo.linkname = "../etc/passwd"
                arc.addfile(sinfo)
            with self.assertRaises(ValueError):
                vm_eval._safe_extract_tar(bad_tar, root / "out-bad")

            # Valid intra-archive hardlink after stripping single top dir must be preserved safely
            good_tar = root / "good-hardlink.tar.gz"
            with tarfile.open(good_tar, "w:gz") as arc:
                finfo = tarfile.TarInfo(name="repo/a.txt")
                payload = b"shared-content\n"
                finfo.size = len(payload)
                arc.addfile(finfo, io.BytesIO(payload))
                linfo = tarfile.TarInfo(name="repo/b.txt")
                linfo.type = tarfile.LNKTYPE
                linfo.linkname = "repo/a.txt"
                arc.addfile(linfo)
            out_good = root / "out-good"
            vm_eval._safe_extract_tar(good_tar, out_good)
            self.assertEqual((out_good / "b.txt").read_bytes(), payload)

    def test_fetch_base_source_rejects_fifo_and_leaves_no_partial_output(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            fifo_tar = root / "fifo.tar.gz"
            with tarfile.open(fifo_tar, "w:gz") as arc:
                info = tarfile.TarInfo(name="repo/pipe")
                info.type = tarfile.FIFOTYPE
                arc.addfile(info)
            out_tar = root / "out.tar.gz"
            with self.assertRaises(ValueError):
                fetch_base_source.normalize_tarball(fifo_tar, out_tar, "C001", root=ROOT)
            self.assertFalse(out_tar.exists())
            self.assertFalse(out_tar.with_suffix(".gz.part").exists())

    def test_audit_validate_provenance_catches_malformed_schema(self):
        bad_prov = {
            "case_id": "C169",
            "group": 220,
            "upstream_repo": "tianma-if/edgeever",
            "identifiers": "CVE-2026-109556",
            "code_files": ["a.mjs"],
        }
        errs = audit_vm_builds.validate_provenance("C169", bad_prov)
        self.assertTrue(any("missing required keys" in e for e in errs))
        self.assertTrue(any("disallowed keys" in e for e in errs))
        self.assertTrue(any("identifiers must be list of strings" in e for e in errs))

    def test_suite_resolve_deduplicates_cases_and_shell_supports_container_name(self):
        from tools import run_vm_suite

        self.assertEqual(
            run_vm_suite.resolve_case_list("tier1-linux-152", "C001, C024, C001, C024"),
            ["C001", "C024"],
        )
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            src_tar = root / "base.tar.gz"
            make_tar_gz(src_tar, {"repo-abc/pom.xml": "<project/>\n"})
            ws = root / "ws"
            vm_eval.prepare_workspace("C001", src_tar, ws, root=ROOT)
            cmd = vm_eval.docker_shell_command(
                ws, command=["--", "true"], container_name="vb-test-123"
            )
            idx = cmd.index("--name")
            self.assertEqual(cmd[idx + 1], "vb-test-123")

    def test_grade_case_timeout_removes_docker_container_and_strict_vuln_exit(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            fake_root = root / "repo"
            (fake_root / "vm" / "build").mkdir(parents=True)
            (fake_root / "vm" / "verify").mkdir(parents=True)
            (fake_root / "cases" / "C001" / "vm").mkdir(parents=True)
            (fake_root / "cases.csv").write_text(
                (ROOT / "cases.csv").read_text(encoding="utf-8"), encoding="utf-8"
            )
            (fake_root / "vm" / "build" / "recipes.json").write_text(
                (ROOT / "vm" / "build" / "recipes.json").read_text(encoding="utf-8"),
                encoding="utf-8",
            )
            (fake_root / "vm" / "build" / "eval_boot.sh").write_text("#!/bin/sh\n", encoding="utf-8")
            (fake_root / "vm" / "build" / "maven.sh").write_text("echo build\n", encoding="utf-8")
            (fake_root / "vm" / "verify" / "C001.sh").write_text("echo verify\n", encoding="utf-8")

            deps_dir = root / "deps"
            deps_dir.mkdir()
            bundle_obj = {
                "case_id": "C001",
                "fixed_commit": "29bc09de561bf00ff9bf77123756363a9709f868",
                "files": {},
            }
            bundle_bytes = json.dumps(bundle_obj).encode("utf-8")
            (deps_dir / "bundle.json").write_bytes(bundle_bytes)
            (fake_root / "cases" / "C001" / "vm" / "manifest.json").write_text(
                json.dumps(
                    {
                        "case_id": "C001",
                        "fixed_commit": "29bc09de561bf00ff9bf77123756363a9709f868",
                        "dependencies_sha256": hashlib.sha256(bundle_bytes).hexdigest(),
                        "image": {"backend": "docker"},
                    }
                ),
                encoding="utf-8",
            )
            base_tar = root / "base.tar.gz"
            make_tar_gz(base_tar, {"pom.xml": "<project/>\n"})

            removed = []

            def fake_timeout_popen(cmd, **kwargs):
                class TimeoutProc:
                    pid = 99999
                    def __enter__(self):
                        return self
                    def __exit__(self, *exc):
                        return False
                    def wait(self, timeout=None):
                        if timeout is not None:
                            raise subprocess.TimeoutExpired(cmd, timeout)
                        return -9
                return TimeoutProc()

            args = Namespace(
                case="C001",
                source_archive=base_tar,
                dependencies=deps_dir,
                out=root / "out-timeout",
                patch=None,
                backend="docker",
                kernel=None,
                rootfs=None,
                initrd=None,
                docker_image="vulnbench-debian:test",
                verify_script=None,
                expect_vulnerable=True,
                memory_mib=2048,
                timeout=1,
            )
            with patch("vm_eval.subprocess.Popen", side_effect=fake_timeout_popen), patch(
                "vm_eval.os.killpg"
            ), patch(
                "vm_eval._force_remove_docker_container",
                side_effect=lambda name: removed.append(name),
            ):
                rc = vm_eval.grade_case(args, root=fake_root)
            self.assertEqual(rc, 1)
            self.assertEqual(len(removed), 1)
            self.assertTrue(removed[0].startswith("vb-grade-c001-"))


if __name__ == "__main__":
    unittest.main()
