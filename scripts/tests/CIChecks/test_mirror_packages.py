"""Tests for scripts/ci/mirror_packages.py: one clone per pinned package, tried again a bounded number of times."""

import contextlib
import io
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/ci"))

import mirror_packages as packages  # noqa: E402

# Git's own clone, or GitHub's refusal for the first `failures` calls.
GIT = """#!/bin/sh
case " $* " in *" clone "*)
  echo x >> "{calls}"
  if [ "$(wc -l < "{calls}")" -le {failures} ]; then
    echo "fatal: could not read Username for 'https://github.com': terminal prompts disabled" >&2
    exit 128
  fi;;
esac
exec "{git}" "$@"
"""


@unittest.skipIf(os.name == "nt", "the stand-in for Git is a shell script; only Mac jobs use the mirror")
class MirrorTests(unittest.TestCase):
    def setUp(self):
        # A Mac job runs these tests after its own mirror, whose Git settings are then in the environment.
        clean = {key: value for key, value in os.environ.items() if not key.startswith("GIT_CONFIG")}
        environment = mock.patch.dict(os.environ, clean, clear=True)
        environment.start()
        self.addCleanup(environment.stop)
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.source, self.copies, self.waits = self.root / "source", self.root / "copies", []
        self.copies.mkdir()
        self.real = subprocess.check_output(["sh", "-c", "command -v git"], text=True).strip()
        self.git("init", "-q", str(self.source))
        (self.source / "Package.swift").write_text("// one\n")
        self.git("-C", str(self.source), "add", ".")
        self.git("-C", str(self.source), "-c", "user.name=t", "-c", "user.email=t@example.org", "-c", "commit.gpgsign=false",
                 "commit", "-q", "-m", "one")
        self.revision = self.git("-C", str(self.source), "rev-parse", "HEAD").strip()

    def git(self, *arguments, **environment):
        return subprocess.check_output([self.real, *arguments], text=True, env=dict(os.environ, **environment))

    def pin(self, **state):
        return {"identity": "swift-one", "location": self.source.as_uri(), "state": {"revision": self.revision, **state}}

    def settings(self, failures, pin=None, **environment):
        """The lines for GITHUB_ENV when the first clones fail, and how many clones were asked for."""
        calls, tools = self.root / "calls", self.root / "bin"
        tools.mkdir()
        (tools / "git").write_text(GIT.format(calls=calls, failures=failures, git=self.real))
        (tools / "git").chmod(0o755)
        path = f"{tools}{os.pathsep}{os.environ['PATH']}"
        self.count = lambda: len(calls.read_text().splitlines())
        with mock.patch.dict(os.environ, dict(environment, PATH=path)), contextlib.redirect_stderr(io.StringIO()):
            return packages.settings([pin or self.pin()], self.copies, self.waits.append)

    def test_a_refused_clone_is_tried_again_after_a_wait(self):
        lines = self.settings(failures=2)
        self.assertEqual((self.count(), self.waits), (3, [15, 45]))
        self.assertEqual(lines[0], "GIT_CONFIG_COUNT=1")

    def test_it_gives_up_after_four_clones(self):
        with self.assertRaisesRegex(SystemExit, "4 clones failed"):
            self.settings(failures=9)
        self.assertEqual((self.count(), self.waits), (4, [15, 45, 90]))

    def test_a_pin_the_repository_lacks_fails_at_once(self):
        with self.assertRaisesRegex(SystemExit, "no commit 0000"):
            self.settings(failures=0, pin=self.pin(revision="0" * 40))
        self.assertEqual((self.count(), self.waits), (1, []))

    def test_later_clones_read_the_copy_whatever_their_home(self):
        lines = self.settings(failures=0)
        self.source.rename(self.root / "unreachable")
        home = self.root / "home"
        home.mkdir()
        self.git("clone", "-q", self.source.as_uri(), str(self.root / "build"), HOME=str(home),
                 **dict(line.split("=", 1) for line in lines))
        self.assertEqual(self.git("-C", str(self.root / "build"), "rev-parse", "HEAD").strip(), self.revision)

    def test_a_setting_the_job_already_has_is_kept(self):
        lines = self.settings(failures=0, GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="core.pager", GIT_CONFIG_VALUE_0="cat")
        self.assertEqual([line.split("=")[0] for line in lines], ["GIT_CONFIG_COUNT", "GIT_CONFIG_KEY_1", "GIT_CONFIG_VALUE_1"])
        self.assertEqual(lines[0], "GIT_CONFIG_COUNT=2")


class WorkflowTests(unittest.TestCase):
    def test_every_mac_job_clones_the_packages_through_the_action(self):
        # parite-pc.yml only runs on the finished import branch, against two frozen checkouts.
        jobs = {}
        for path in sorted((ROOT / ".github/workflows").glob("*.yml")):
            if path.name != "parite-pc.yml":
                parts = re.split(r"(?m)^  ([\w-]+):\n", path.read_text(encoding="utf-8"))
                jobs.update({f"{path.name} {name}": body for name, body in zip(parts[1::2], parts[2::2])
                             if "runs-on: xcode-" in body})
        self.assertGreaterEqual(len(jobs), 7)
        self.assertEqual([job for job, body in jobs.items() if "uses: ./.github/actions/swift-packages\n" not in body], [])


if __name__ == "__main__":
    unittest.main()
