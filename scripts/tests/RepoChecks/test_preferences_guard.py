"""Tests for scripts/preferences_guard.py: a command that writes in the watched Preferences fails the run."""

from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest

GUARD = Path(__file__).resolve().parents[2] / "preferences_guard.py"


class PreferencesGuardTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.folder = Path(scratch.name, "Preferences")
        self.folder.mkdir()

    def run_guard(self, *names, script=None, status=0, folder=None):
        """The guard around a command that writes one plist per name."""
        script = script or (f"import pathlib, plistlib, sys\nfor name in {names!r}:\n"
                            f"    path = pathlib.Path({str(self.folder)!r}, name)\n    path.parent.mkdir(exist_ok=True)\n"
                            f"    path.write_bytes(plistlib.dumps({{'page': 'secret'}}))\nsys.exit({status})")
        return subprocess.run([sys.executable, str(GUARD), "--preferences", str(folder or self.folder), "--",
                               sys.executable, "-c", script], capture_output=True, text=True)

    def test_a_new_file_fails_and_only_its_keys_are_named(self):
        for name in ("palette-0C278DEE.plist", "com.apple.dt.xctest.tool.plist", "org.nxnative.0100000000001000.plist"):
            with self.subTest(name=name):
                result = self.run_guard(name)
                self.assertEqual(result.returncode, 1)
                self.assertIn(f'created "{name}"', result.stderr)
                self.assertIn("page", result.stderr)
                self.assertNotIn("secret", result.stderr)

    def test_a_change_in_a_domain_of_the_tests_or_the_app_fails(self):
        names = ("com.apple.dt.xctest.tool.plist", "app.oortnx.mac.plist", "io.github.sofianbll.oortnx.dev.plist",
                 "local.nxlibrary.plist", "org.nxnative.0100000000001000.plist")
        for name in names:
            with self.subTest(name=name):
                (self.folder / name).write_bytes(plistlib.dumps({"page": "before"}))
                result = self.run_guard(name)
                self.assertEqual(result.returncode, 1)
                self.assertIn(f'modified "{name}"', result.stderr)

    def test_what_macos_and_open_apps_save_does_not_fail(self):
        (self.folder / "com.example.editor.plist").write_bytes(plistlib.dumps({"window": 1}))
        result = self.run_guard("com.example.editor.plist", "com.apple.xpc.activity2.plist", ".GlobalPreferences.plist",
                                "ByHost/com.apple.fixture.C5A3496E.plist", "diagnostics_agent.plist")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_an_unobservable_folder_blocks_the_command(self):
        blocked = self.folder / "not-a-directory"
        blocked.touch()
        marker = self.folder.parent / "ran"
        result = self.run_guard(script=f"open({str(marker)!r}, 'w').close()", folder=blocked)
        self.assertEqual(result.returncode, 1)
        self.assertIn("cannot observe Preferences before", result.stderr)
        self.assertFalse(marker.exists())

    # Linux has no such folder: the tests run there too.
    def test_an_absent_folder_is_empty(self):
        self.assertEqual(self.run_guard(script="pass", folder=self.folder / "absent").returncode, 0)

    def test_the_command_status_is_kept(self):
        self.assertEqual(self.run_guard(status=3).returncode, 3)


if __name__ == "__main__":
    unittest.main()
