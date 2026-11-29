"""The candidate gate never promotes a skipped suite or a different commit."""

from pathlib import Path
import subprocess
import sys
import unittest

SCRIPT = Path(__file__).resolve().parents[2] / "ci_complete.py"
COMMIT = "a" * 40
REF = f"refs/heads/ci/candidate/{COMMIT}"


class CompleteCITests(unittest.TestCase):
    def gate(self, ref=REF, **override):
        results = dict.fromkeys(("rules", "mac", "linux", "windows"), "success") | override
        flags = [value for name, result in results.items() for value in (f"--{name}", result)]
        return subprocess.run([sys.executable, SCRIPT, COMMIT, ref, *flags], capture_output=True, text=True)

    def test_exact_and_complete(self):
        self.assertEqual(self.gate().returncode, 0)

    def test_wrong_ref_never_qualifies(self):
        for ref in ("refs/heads/main", "refs/heads/chore/ci-platforms", REF[:-1] + "b"):
            with self.subTest(ref=ref):
                result = self.gate(ref)
                self.assertEqual(result.returncode, 1)
                self.assertIn("exact commit", result.stderr)

    def test_missing_or_non_green_platform_is_a_failure(self):
        for name in ("rules", "mac", "linux", "windows"):
            for status in ("", "skipped", "failure", "cancelled", "neutral"):
                with self.subTest(name=name, status=status):
                    result = self.gate(**{name: status})
                    self.assertEqual(result.returncode, 1)
                    self.assertIn(f"success from: {name}", result.stderr)
