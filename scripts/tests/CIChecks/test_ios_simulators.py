"""A candidate runs the iPhone and iPad simulators when it changes the app, and whenever that cannot be told."""

from itertools import product
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import textwrap
import unittest

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "scripts/ci_ios_simulators.py"
WORKFLOWS = ROOT / ".github/workflows"


class Repository:
    """A temporary repository: one commit on main, then a branch."""

    def __init__(self, folder):
        self.folder = Path(folder)
        self.git("init", "--quiet", "--initial-branch=main")
        self.commit("mobile/Package.swift", "mobile/App/App.swift", "apps/mac/Main.swift", "core/OortCore/Tokens.swift", "VERSION")
        self.git("switch", "--quiet", "--create", "work")

    def git(self, *args):
        subprocess.run(["git", "-c", "user.name=test", "-c", "user.email=test@example.invalid", *args], cwd=self.folder,
                       check=True, capture_output=True)

    def commit(self, *paths):
        for path in paths:
            file = self.folder / path
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(file.read_text() + "\nchanged" if file.exists() else "new")
        self.git("add", "--all")
        self.git("commit", "--quiet", "--message", "change")

    def answer(self, main="main"):
        result = subprocess.run([sys.executable, SCRIPT, "--root", self.folder, "--main", main], capture_output=True, text=True)
        assert result.returncode == 0, result.stderr
        return result.stdout


class WhenTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.repo = Repository(folder.name)

    def test_a_change_to_the_mac_alone_leaves_them_out(self):
        self.repo.commit("apps/mac/Main.swift", "docs/notes.md")
        self.assertEqual(self.repo.answer(), "ios_simulators=false\n")

    def test_a_new_version_number_alone_leaves_them_out(self):
        self.repo.commit("VERSION", "CHANGELOG.md")
        self.assertEqual(self.repo.answer(), "ios_simulators=false\n")

    def test_what_the_app_is_made_of_runs_them(self):
        for path in ("mobile/App/App.swift", "core/OortCore/Tokens.swift", "Package.swift", ".github/workflows/ci.yml"):
            with self.subTest(path=path):
                self.repo.git("switch", "--quiet", "--force-create", "work", "main")
                self.repo.commit(path, "apps/mac/Main.swift")
                self.assertEqual(self.repo.answer(), "ios_simulators=true\n")

    def test_a_change_made_several_commits_ago_still_counts(self):
        self.repo.commit("mobile/App/App.swift")
        self.repo.commit("apps/mac/Main.swift")
        self.assertEqual(self.repo.answer(), "ios_simulators=true\n")

    def test_a_file_moved_out_of_the_app_runs_them(self):
        self.repo.git("mv", "mobile/App/App.swift", "apps/mac/App.swift")
        self.repo.git("commit", "--quiet", "--message", "move")
        self.assertEqual(self.repo.answer(), "ios_simulators=true\n")

    def test_what_main_alone_changed_does_not_count(self):
        self.repo.commit("apps/mac/Main.swift")
        self.repo.git("switch", "--quiet", "main")
        self.repo.commit("mobile/App/App.swift")
        self.repo.git("switch", "--quiet", "work")
        self.assertEqual(self.repo.answer(), "ios_simulators=false\n")

    def test_a_name_that_is_not_text_does_not_stop_the_plan(self):
        blob = subprocess.run(["git", "hash-object", "-w", "VERSION"], cwd=self.repo.folder, check=True, capture_output=True).stdout.strip()
        # Straight into the index: the Mac's disk refuses such a name.
        subprocess.run(["git", "update-index", "-z", "--index-info"], cwd=self.repo.folder, check=True, capture_output=True,
                       input=b"100644 " + blob + b"\tapps/mac/\xff.swift\0")
        self.repo.git("commit", "--quiet", "--message", "odd name")
        self.assertEqual(self.repo.answer(), "ios_simulators=false\n")

    def test_no_main_to_compare_with_runs_them(self):
        self.repo.commit("apps/mac/Main.swift")
        self.assertEqual(self.repo.answer(main="origin/main"), "ios_simulators=true\n")

    def test_nothing_changed_runs_them(self):
        self.assertEqual(self.repo.answer(), "ios_simulators=true\n")


class MobileVerdictTests(unittest.TestCase):
    """The shell of the Mobile verdict job, run as written."""

    @classmethod
    def setUpClass(cls):
        text = (WORKFLOWS / "ci-mobile.yml").read_text(encoding="utf-8")
        step = text[text.index("- name: Require explicit results"):]
        cls.script = textwrap.dedent(re.search(r"run: \|\n(.*)", step, re.S)[1])

    def passes(self, simulator, **flags):
        env = {"MOBILE": "success", "ANDROID_CHECKS": "skipped", "ANDROID_APK": "skipped", "ANDROID_EMULATOR": "skipped",
               "IOS": "true", "ANDROID": "false", "FULL": "true", "SIMULATORS": "true", "SIMULATOR": simulator} | flags
        return subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", self.script], env=env,
                              capture_output=True).returncode == 0

    def test_simulators_that_were_asked_for_must_be_green(self):
        self.assertTrue(self.passes("success"))
        for result in ("skipped", "failure", "cancelled", ""):
            with self.subTest(result=result):
                self.assertFalse(self.passes(result))

    def test_simulators_left_out_must_be_skipped_and_nothing_else(self):
        self.assertTrue(self.passes("skipped", SIMULATORS="false"))
        for result in ("failure", "cancelled", ""):
            with self.subTest(result=result):
                self.assertFalse(self.passes(result, SIMULATORS="false"))

    def test_the_app_still_builds_and_tests_without_them(self):
        for result in ("skipped", "failure", "cancelled"):
            with self.subTest(result=result):
                self.assertFalse(self.passes("skipped", SIMULATORS="false", MOBILE=result))

    def test_leaving_them_out_changes_nothing_for_android(self):
        for emulator, simulators in product(("success", "skipped", "failure"), ("true", "false")):
            with self.subTest(emulator=emulator, simulators=simulators):
                passed = self.passes("success" if simulators == "true" else "skipped", SIMULATORS=simulators, ANDROID="true",
                                     ANDROID_CHECKS="success", ANDROID_APK="success", ANDROID_EMULATOR=emulator)
                self.assertEqual(passed, emulator == "success")


class WiringTests(unittest.TestCase):
    def test_the_answer_goes_from_the_plan_to_the_simulators_and_the_verdict(self):
        read = {name: (WORKFLOWS / f"{name}.yml").read_text(encoding="utf-8") for name in ("ci-plan", "ci-complete", "ci-mobile")}
        self.assertIn("python3 scripts/ci_ios_simulators.py", read["ci-plan"])
        self.assertIn("value: ${{ jobs.areas.outputs.ios_simulators }}", read["ci-plan"])
        self.assertIn("ios_simulators: ${{ steps.decide.outputs.ios_simulators }}", read["ci-plan"])
        # No answer runs them, and then fails the verdict.
        self.assertIn("simulators: ${{ needs.prepare.outputs.ios_simulators != 'false' }}", read["ci-complete"])
        self.assertIn("IOS_SIMULATORS: ${{ needs.prepare.outputs.ios_simulators }}", read["ci-complete"])
        self.assertIn('--ios-simulators "$IOS_SIMULATORS"', read["ci-complete"])
        self.assertIn("if: inputs.ios && inputs.full && inputs.simulators", read["ci-mobile"])


if __name__ == "__main__":
    unittest.main()
