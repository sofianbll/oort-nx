"""The original probe glob is partitioned exactly once, and failures reach CI."""

from contextlib import redirect_stderr
from io import StringIO
import os
from pathlib import Path
import plistlib
import sys
import tempfile
import time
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
        with tempfile.TemporaryDirectory() as package:
            services = Path(package) / "apps/mac/OortMac/Services"
            services.mkdir(parents=True)
            (services / "MacPlatformServices.swift").write_text("PlatformServices.register(imageResizer: Fake())\n")
            (services / "Fake.swift").write_text("struct Fake {}\n")
            with patch("probe_start.subprocess.run") as build, \
                 patch("probe_start.subprocess.check_output", return_value="/products\n") as location:
                self.assertEqual(build_probe(package, product="ProfileScreenProbe", jobs=2, environment=fixture),
                                 Path("/products/ProfileScreenProbe"))
            # The probe in the app's module starts in ProbeStart.swift, with the Mac joints.
            self.assertIn("MacPlatformServices.register()", (services / "ProbeStart.swift").read_text())
            self.assertIn("_oortProbeStart", build.call_args.args[0])
            self.assertNotIn("-DOORT_NO_JOINTS", build.call_args.args[0])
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

    def test_stuck_probe_is_named_and_killed_with_its_children_and_the_next_one_runs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            child_pid = root / "child.pid"
            stuck = root / "run_stuck.py"
            stuck.write_text("import subprocess, time\nfrom pathlib import Path\n"
                             f"Path({str(child_pid)!r}).write_text(str(subprocess.Popen(['sleep', '600']).pid))\n"
                             "time.sleep(600)\n")
            executed = root / "executed"
            passed = root / "run_pass.py"
            passed.write_text(f"from pathlib import Path\nPath({str(executed)!r}).touch()\n")
            report = StringIO()
            with redirect_stderr(report):
                self.assertEqual(checks.run([stuck, passed], root, root / "Preferences", shared_timeout=3), 1)
            self.assertIn("run_stuck.py: stuck for more than 3s", report.getvalue())
            self.assertTrue(executed.exists())
            child = int(child_pid.read_text())
            deadline = time.monotonic() + 10
            while time.monotonic() < deadline:
                try:
                    os.kill(child, 0)
                except ProcessLookupError:
                    break
                time.sleep(0.05)
            else:
                self.fail("the stuck probe's child survived the kill")

    def test_a_probe_that_compiles_its_own_package_gets_the_longer_limit(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            probe = root / "run_cold.py"
            probe.write_text("import time\ntime.sleep(1.5)  # build_probe(package)\n")
            limits = {"shared_timeout": 0.2, "standalone_timeout": 60}
            self.assertEqual(checks.run([probe], root, root / "Preferences", **limits), 0)
            probe.write_text("import time\ntime.sleep(1.5)\n")
            report = StringIO()
            with redirect_stderr(report):
                self.assertEqual(checks.run([probe], root, root / "Preferences", **limits), 1)
            self.assertIn("run_cold.py: stuck for more than 0.2s", report.getvalue())
        # The slowest standalone probe that passed in CI took 848 s, compilation included.
        self.assertGreater(checks.STANDALONE_TIMEOUT, 848)

    def test_account_preferences_changes_are_logged_without_failing_the_probe(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            preferences = root / "Library/Preferences"
            preferences.mkdir(parents=True)
            probe = root / "probe.py"
            for name, starting, change, expected in (
                ("com.apple.fixture.plist", None, "write({'new': 'private'})", 'created "com.apple.fixture.plist"'),
                ("com.apple.fixture.plist", {"old": "private"}, "p.unlink()", 'deleted "com.apple.fixture.plist"'),
                ("io.github.oort.test.plist", {"old": "private", "changed": "before"},
                 "write({'new': 'private', 'changed': 'after'})", 'modified "io.github.oort.test.plist"'),
                ("test.plist", None, "write({'temporary': True}); p.unlink()", "possible transient entry"),
            ):
                with self.subTest(name=name, change=change):
                    plist = preferences / name
                    plist.unlink(missing_ok=True)
                    if starting is not None:
                        plist.write_bytes(plistlib.dumps(starting))
                    probe.write_text(f"import plistlib\nfrom pathlib import Path\np = Path({str(plist)!r})\n"
                                     f"def write(values): p.write_bytes(plistlib.dumps(values))\n{change}\n")
                    error = StringIO()
                    with redirect_stderr(error):
                        self.assertEqual(checks.run([probe], root, preferences), 0)
                    self.assertIn("account Preferences (observation)", error.getvalue())
                    self.assertIn(expected, error.getvalue())
                    self.assertNotIn("private", error.getvalue())
                    if starting and "changed" in starting:
                        self.assertIn('"added": ["new"], "removed": ["old"], "changed": ["changed"]', error.getvalue())

    def test_atomic_plist_replacement_is_reported_as_a_modification(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            preferences = root / "Library/Preferences"
            (preferences / "ByHost").mkdir(parents=True)
            names = ("com.apple.fixture.plist", ".GlobalPreferences.plist", "ByHost/system.plist")
            for name in names:
                (preferences / name).write_bytes(plistlib.dumps({"counter": 1}))
            probe = root / "probe.py"
            probe.write_text(f"import plistlib\nfrom pathlib import Path\nroot = Path({str(preferences)!r})\n"
                             f"for name in {names!r}:\n"
                             "    target = root / name\n"
                             "    staged = target.with_suffix('.tmp')\n"
                             "    staged.write_bytes(plistlib.dumps({'counter': 2}))\n"
                             "    staged.replace(target)\n")
            report = StringIO()
            with redirect_stderr(report):
                self.assertEqual(checks.run([probe], root, preferences), 0)
            for name in names:
                self.assertIn(f'modified "{name}"', report.getvalue())
            self.assertEqual(report.getvalue().count('"changed": ["counter"]'), len(names))
            self.assertNotIn("possible transient entry", report.getvalue())

    def test_unavailable_preferences_journal_does_not_mask_a_probe_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            probe = root / "probe.py"
            report = StringIO()
            for snapshots, exit_code in (
                ([PermissionError()], 0),
                ([{}, PermissionError()], 0),
                ([{}, PermissionError()], 7),
            ):
                with self.subTest(snapshots=snapshots, exit_code=exit_code):
                    probe.write_text(f"raise SystemExit({exit_code})\n")
                    with patch.object(checks, "preferences_snapshot", side_effect=snapshots), redirect_stderr(report):
                        self.assertEqual(checks.run([probe], root, root / "Preferences"), int(exit_code != 0))
            self.assertEqual(report.getvalue().count("cannot observe"), 3)

    def test_preferences_in_probe_home_are_allowed(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            preferences = root / "Library/Preferences"
            preferences.mkdir(parents=True)
            probe = root / "probe.py"
            probe.write_text("from pathlib import Path\n(Path.home() / 'preferences.plist').write_text('fixture')\n")
            self.assertEqual(checks.run([probe], root, preferences), 0)
            self.assertEqual(list(preferences.iterdir()), [])
