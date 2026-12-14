"""The candidate gate never promotes a skipped suite or a different commit."""

from pathlib import Path
import subprocess
import sys
import unittest

SCRIPT = Path(__file__).resolve().parents[2] / "ci_complete.py"
COMMIT = "a" * 40
REF = f"refs/heads/ci/candidate/{COMMIT}"


class CompleteCITests(unittest.TestCase):
    def gate(self, ref=REF, presence=None, release="false", commit=COMMIT, **override):
        presence = dict.fromkeys(("windows", "linux-desktop", "ios", "android"), "true") if presence is None else presence
        results = dict.fromkeys(("rules", "mac", "parcours", "linux", "windows", "mobile"), "success")
        results |= {"release": release, "packages": "skipped"} | override
        flags = [value for name, result in (results | {f"{name}-present": flag for name, flag in presence.items()}).items()
                 for value in (f"--{name}", result)]
        return subprocess.run([sys.executable, SCRIPT, commit, ref, *flags], capture_output=True, text=True)

    def test_exact_and_complete(self):
        self.assertEqual(self.gate().returncode, 0)

    def test_release_cannot_skip_package_certification(self):
        self.assertEqual(self.gate(release="true", packages="success").returncode, 0)
        self.assertEqual(self.gate(release="true").returncode, 1)

    def test_wrong_ref_never_qualifies(self):
        for ref in ("refs/heads/main", "refs/heads/chore/ci-platforms", REF[:-1] + "b"):
            with self.subTest(ref=ref):
                result = self.gate(ref)
                self.assertEqual(result.returncode, 1)
                self.assertIn("exact commit", result.stderr)

    # Packages could be certified without an unambiguous commit even though the branch text matches.
    def test_matching_candidate_ref_is_not_enough_with_a_short_commit(self):
        short = COMMIT[:7]
        result = self.gate(ref=f"refs/heads/ci/candidate/{short}", commit=short)
        self.assertEqual(result.returncode, 1)
        self.assertIn("exact commit", result.stderr)

    def test_missing_or_non_green_platform_is_a_failure(self):
        for name in ("rules", "mac", "parcours", "linux", "windows", "mobile"):
            for status in ("", "skipped", "failure", "cancelled", "neutral"):
                with self.subTest(name=name, status=status):
                    result = self.gate(**{name: status})
                    self.assertEqual(result.returncode, 1)
                    self.assertIn(f"{name} (expected success)", result.stderr)

    def test_absent_ports_are_reported_but_unknown_presence_fails(self):
        presence = dict.fromkeys(("windows", "linux-desktop", "ios", "android"), "false")
        result = self.gate(presence=presence, windows="skipped", mobile="skipped")
        self.assertEqual(result.returncode, 0)
        self.assertIn("windows: not applicable", result.stdout)
        self.assertEqual(self.gate(presence=presence | {"linux-desktop": ""}, windows="skipped", mobile="skipped").returncode, 1)
