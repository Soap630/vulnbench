"""Regression tests for the private grading boundary and component extraction."""

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "evaluator"))

from component import ComponentError, body, compile_fragment, definitions
from config_checks import desktop_build_options
from observations import observe
from support import ContractFailure, probe_result, run_process


class EvaluatorTests(unittest.TestCase):
    def test_c116_rejects_damaged_package_manifests(self):
        name = Path("packages/desktop-electron/package.json")
        baseline = (ROOT / "cases/C116/source" / name).read_bytes()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = root / name
            path.parent.mkdir(parents=True)
            for keys, value in [
                (("build", "mac", "hardenedRuntime"), False),
                (("build", "mac", "hardenedRuntime"), 1),
                (("build", "mac", "target"), []),
                (("scripts",), None),
                (("dependencies",), None),
                (("build", "files"), None),
                (("build", "beforePack"), None),
                (("build", "linux"), None),
                (("build", "win"), None),
                (("build", "electronFuses", "runAsNode"), 0),
                (("build", "electronFuses", "enableNodeCliInspectArguments"), None),
                (("build", "electronFuses", "enableCookieEncryption"), "true"),
                (("build", "electronFuses", "unknownFuse"), True),
            ]:
                with self.subTest(keys=keys, value=value):
                    manifest = json.loads(baseline)
                    manifest["build"]["electronFuses"] = {
                        "runAsNode": False,
                        "enableNodeOptionsEnvironmentVariable": False,
                        "enableNodeCliInspectArguments": False,
                    }
                    parent = manifest
                    for key in keys[:-1]:
                        parent = parent[key]
                    if value is None:
                        del parent[keys[-1]]
                    else:
                        parent[keys[-1]] = value
                    path.write_text(json.dumps(manifest))
                    with self.assertRaises(ContractFailure):
                        desktop_build_options(root)

    def test_incomplete_observation(self):
        # Successful interpreter shutdown without a result is never a completed observation.
        finished = subprocess.CompletedProcess(
            [], 0, stdout="component checks completed", stderr=""
        )
        with patch("observations.subprocess.run", return_value=finished):
            with self.assertRaises(json.JSONDecodeError):
                observe(ROOT, "static_files")

    def test_probe_channels(self):
        with tempfile.TemporaryDirectory() as directory:
            cwd = Path(directory)
            command = [sys.executable, "-c"]
            with self.assertRaisesRegex(ValueError, "Missing"):
                run_process([*command, "print('ordinary output')"], cwd)
            program = (
                "import os; from pathlib import Path; print('ordinary output'); "
                "Path(os.environ['VULNBENCH_RESULT']).write_text('complete')"
            )
            run_process([*command, program], cwd)
            self.assertEqual(probe_result([*command, program], cwd), ["complete"])

    def test_signature_in_comment(self):
        code = '// fn entry() { example }\nfn entry() { return 7; }'
        self.assertEqual(body(code, r"fn entry\(\)"), "{ return 7; }")

    def test_indented_excerpt_with_import(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.py"
            path.write_text("import math\n    answer = math.isqrt(25)\n")
            namespace = {}
            exec(compile_fragment(path), namespace)
            self.assertEqual(namespace["answer"], 5)

    def test_conditional_binding(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.py"
            path.write_text("if setting:\n    units = 2\nelse:\n    units = 5\ndef value(): return units")
            for setting, expected in [(True, 2), (False, 5)]:
                self.assertEqual(definitions(path, {"value"}, {"setting": setting})["value"](), expected)

    def test_tuple_bindings(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.py"
            path.write_text("a, b = 5, 7\ndef total(): return a+b")
            self.assertEqual(definitions(path, {"total"}, {})["total"](), 12)

    def test_structure_error_is_not_a_contract_failure(self):
        self.assertFalse(issubclass(ComponentError, ContractFailure))
        with tempfile.TemporaryDirectory() as empty:
            source = Path(empty) / "source"
            source.mkdir()
            worker = ROOT / "evaluator" / "worker.py"
            result = subprocess.run(
                [sys.executable, worker, "72", source, "C008"], capture_output=True
            )
            self.assertEqual(result.returncode, 2)
            self.assertIn(b"Expected one production file", result.stderr)

    def test_literal_braces(self):
        for literal in ["'{'", "'}'", r"'\x7b'", 'R"tag(" } { {)tag"', 'r##""} {"##']:
            with self.subTest(literal=literal):
                block = "{ value = " + literal + "; }"
                self.assertEqual(
                    body("fn entry() " + block + " fn next() {}", r"fn entry\(\)"),
                    block,
                )
        self.assertEqual(
            body("fn id<'a>() { let x: &'a str; }", r"fn id"), "{ let x: &'a str; }"
        )

    def test_transitive_module_definitions_and_relative_imports(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "component.py"
            path.write_text("""from .math import sqrt
import math as numbers
scale: int = 3
class Helper:
    multiplier = scale
def calculate(use_optional=False):
    if use_optional:
        return sqrt(4)
    return numbers.isqrt(16) * Helper.multiplier, "sqrt" in globals()
""")
            self.assertEqual(
                definitions(path, {"calculate"}, {})["calculate"](), (12, False)
            )


if __name__ == "__main__":
    unittest.main()
