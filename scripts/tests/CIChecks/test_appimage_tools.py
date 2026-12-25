"""Tests for scripts/ci/appimage_tools.py: checked AppImage tools, downloaded only when the cache lacks them."""

import contextlib
import hashlib
import io
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock
import urllib.error

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts/ci"))

import appimage_tools as tools  # noqa: E402

URL = "https://example.org/tool"


def refused():
    return urllib.error.HTTPError(URL, 403, "Forbidden", None, None)


@unittest.skipIf(os.name == "nt", "file modes; only the Linux job uses these tools")
class ToolTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.store, self.tauri = self.root / "store", self.root / "tauri"
        self.store.mkdir()
        self.asked, self.waits = [], []
        errors = contextlib.redirect_stderr(io.StringIO())
        errors.__enter__()
        self.addCleanup(errors.__exit__, None, None, None)

    def answers(self, *answers):
        """A stand-in for the network that gives each answer in turn, or raises it."""
        remaining = list(answers)

        def fetch(url):
            self.asked.append(url)
            answer = remaining.pop(0)
            if isinstance(answer, Exception):
                raise answer
            return answer
        return fetch

    def keep(self, *answers, content=b"tool"):
        source = (URL, hashlib.sha256(content).hexdigest())
        return tools.keep("tool", source, self.store, self.answers(*answers), self.waits.append)

    def test_a_refused_download_is_tried_again_after_a_wait(self):
        self.assertEqual(self.keep(refused(), refused(), b"tool").read_bytes(), b"tool")
        self.assertEqual((len(self.asked), self.waits), (3, [15, 45]))

    def test_it_gives_up_after_four_downloads(self):
        with self.assertRaisesRegex(SystemExit, "4 downloads failed"):
            self.keep(*[refused()] * 4)
        self.assertEqual((len(self.asked), self.waits), (4, [15, 45, 90]))

    def test_a_checked_file_in_the_cache_needs_no_network(self):
        (self.store / "tool").write_bytes(b"tool")
        self.keep()
        self.assertEqual(self.asked, [])

    def test_a_changed_file_in_the_cache_is_replaced(self):
        (self.store / "tool").write_bytes(b"other")
        self.assertEqual(self.keep(b"tool").read_bytes(), b"tool")

    def test_a_file_replaced_at_its_address_stops_the_job_and_is_not_kept(self):
        with self.assertRaisesRegex(SystemExit, "update its pin"):
            self.keep(b"other")
        self.assertEqual((len(self.asked), self.waits, list(self.store.iterdir())), (1, [], []))

    def prepare(self):
        """Both folders filled from invented tools, and the environment lines."""
        def source(name):
            return URL + "/" + name, hashlib.sha256(name.encode()).hexdigest()
        with mock.patch.object(tools, "TAURI_TOOLS", {name: source(name) for name in tools.TAURI_TOOLS}), \
                mock.patch.object(tools, "RUNTIME_SOURCE", source(tools.RUNTIME)):
            return tools.prepare(self.store, self.tauri, lambda url: self.asked.append(url) or url.split("/")[-1].encode())

    def test_tauri_finds_every_tool_and_the_plugin_stand_in_cannot_run(self):
        self.prepare()
        modes = {path.name: os.access(path, os.X_OK) for path in self.tauri.iterdir()}
        self.assertEqual(modes, {"AppRun-x86_64": True, "linuxdeploy-07333c6-x86_64.AppImage": True,
                                 "linuxdeploy-plugin-appimage.AppImage": False})

    def test_the_build_gets_the_runtime_and_no_way_to_download(self):
        self.assertEqual(self.prepare(), [f"LDAI_RUNTIME_FILE={self.store / 'runtime-x86_64'}",
                                          "TAURI_BUNDLER_TOOLS_GITHUB_MIRROR=http://127.0.0.1:9"])

    def test_what_tauri_writes_in_its_copy_does_not_reach_the_cache(self):
        self.prepare()
        (self.tauri / "linuxdeploy-07333c6-x86_64.AppImage").write_bytes(b"patched")
        self.asked.clear()
        self.prepare()
        self.assertEqual(self.asked, [])


class WorkflowTests(unittest.TestCase):
    def test_the_linux_job_checks_the_tools_before_it_bundles(self):
        workflow = (ROOT / ".github/workflows/ci-linux.yml").read_text(encoding="utf-8")
        steps = ["key: appimage-tools-${{ hashFiles('scripts/ci/appimage_tools.py') }}",
                 "run: python3 scripts/ci/appimage_tools.py ~/.cache/oort-appimage-tools", "npx tauri build"]
        places = [workflow.find(step) for step in steps]
        self.assertNotIn(-1, places)
        self.assertEqual(places, sorted(places))


if __name__ == "__main__":
    unittest.main()
