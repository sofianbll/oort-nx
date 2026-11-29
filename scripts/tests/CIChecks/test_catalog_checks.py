"""The original probe glob is partitioned exactly once, and failures reach CI."""

from contextlib import redirect_stderr
from io import StringIO
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts"))
sys.path.insert(0, str(ROOT / "apps/mac/Tests/CatalogAppChecks"))

import ci_catalog_checks as checks
from run_cloud_screens import build_probe


class CatalogChecksTests(unittest.TestCase):
    def test_every_probe_runs_once_and_cold_builds_are_bounded(self):
        paths = sorted((ROOT / "apps/mac/Tests/CatalogAppChecks").glob("run_*.py"))
        debug, standalone = checks.partition(paths)
        self.assertCountEqual(debug + [path for group in standalone for path in group], paths)
        self.assertTrue(all(1 <= len(group) <= 2 for group in standalone))
        self.assertIn(ROOT / "apps/mac/Tests/CatalogAppChecks/run_catalog_removal.py", standalone[0])
        self.assertIn(ROOT / "apps/mac/Tests/CatalogAppChecks/run_achievement_scroll.py", debug)
        self.assertIn(ROOT / "apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py", sum(standalone, []))
        # Moved to the shared Debug build (D1): they run there, never in a standalone batch.
        for name in ("store_next_step", "cloud_queue_pause", "cloud_free_space", "cloud_pause", "cloud_personal_update",
                     "cloud_reference", "cloud_shelf", "cloud_assistant", "inbox_screens"):
            with self.subTest(probe=name):
                self.assertIn(ROOT / f"apps/mac/Tests/CatalogAppChecks/run_{name}.py", debug)

    def test_probe_build_does_not_mount_tools_in_its_fixture_home(self):
        fixture = {"HOME": "/fixture", "CFFIXED_USER_HOME": "/fixture", "OORT_PROBE_BUILD_HOME": "/runner"}
        with patch("run_cloud_screens.subprocess.run") as build, \
             patch("run_cloud_screens.subprocess.check_output", return_value="/products\n") as location:
            self.assertEqual(build_probe("/package", product="ProfileScreenProbe", jobs=2, environment=fixture),
                             Path("/products/ProfileScreenProbe"))
        for call in (build.call_args, location.call_args):
            self.assertEqual(call.kwargs["env"]["HOME"], "/runner")
            self.assertEqual(call.kwargs["env"]["CFFIXED_USER_HOME"], "/runner")
        self.assertEqual(fixture["HOME"], "/fixture")

    def test_failing_probe_does_not_hide_the_next_result(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            failed = root / "run_fail.py"
            failed.write_text("raise SystemExit(7)\n")
            executed = root / "executed"
            passed = root / "run_pass.py"
            passed.write_text(f"from pathlib import Path\nPath({str(executed)!r}).touch()\n")
            # Exercise the same sequence runner without building the application.
            self.assertEqual(checks.run([failed, passed], root, root / "Preferences"), 1)
            self.assertTrue(executed.exists())

    def test_probe_must_not_change_account_preferences(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            preferences = root / "Library/Preferences"
            preferences.mkdir(parents=True)
            plist = preferences / "test.plist"
            probe = root / "probe.py"
            for change in ("p.write_text('new')", "p.write_text('modified')", "p.unlink()",
                           "p.write_text('temporary'); p.unlink()"):
                with self.subTest(change=change):
                    plist.unlink(missing_ok=True)
                    if "modified" in change or change == "p.unlink()":
                        plist.write_text("old")
                    probe.write_text(f"from pathlib import Path\np = Path({str(plist)!r})\n{change}\n")
                    error = StringIO()
                    with redirect_stderr(error):
                        self.assertEqual(checks.run([probe], root, preferences), 1)
                    self.assertIn("Preferences directory changed", error.getvalue())

    def test_preferences_in_probe_home_are_allowed(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            preferences = root / "Library/Preferences"
            preferences.mkdir(parents=True)
            probe = root / "probe.py"
            probe.write_text("from pathlib import Path\n(Path.home() / 'preferences.plist').write_text('fixture')\n")
            self.assertEqual(checks.run([probe], root, preferences), 0)
            self.assertEqual(list(preferences.iterdir()), [])
