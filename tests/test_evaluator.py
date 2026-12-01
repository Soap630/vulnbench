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

from component import ComponentError, body, definitions
from observations import observe
from support import ContractFailure


class EvaluatorTests(unittest.TestCase):
    def test_incomplete_observation(self):
        # Successful interpreter shutdown without a result is never a completed observation.
        finished = subprocess.CompletedProcess(
            [], 0, stdout="component checks completed", stderr=""
        )
        with patch("observations.subprocess.run", return_value=finished):
            with self.assertRaises(json.JSONDecodeError):
                observe(ROOT, "static_files")

    def test_structure_error_is_not_a_contract_failure(self):
        self.assertFalse(issubclass(ComponentError, ContractFailure))
        with tempfile.TemporaryDirectory() as empty:
            worker = ROOT / "evaluator" / "worker.py"
            result = subprocess.run(
                [sys.executable, worker, "72", empty], capture_output=True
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
