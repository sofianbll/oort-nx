import contextlib
import io
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

from support import ROOT

sys.path.insert(0, str(ROOT / "scripts"))
import release_metadata as metadata
import generate_pc_version as pc_version


class ReleaseMetadataTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.git("init", "-q")
        self.pin = "a" * 40
        self.repo = "https://github.com/fixture/nxnative"
        self.write("VERSION", "1.2.3\n")
        self.write(metadata.ENGINE_PIN, json.dumps({"commit": self.pin, "repository": self.repo}))

    def git(self, *args):
        return subprocess.run(["git", *args], cwd=self.root, check=True, capture_output=True, text=True)

    def write(self, path, text):
        path = self.root / path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def test_version_rejects_mismatched_tag_and_ignores_platform_history(self):
        self.write("CHANGELOG.md", "## 1.2.3 — 2026-11-29\n\n- A change.\n")
        for ref in ("refs/heads/main", "refs/tags/v1.2.3", "refs/tags/windows-v0.1.0-alpha.1"):
            metadata.check_version(self.root, ref)
        for ref in ("refs/tags/v1.2.4", "refs/tags/v1.2.3-beta.1"):
            with self.assertRaisesRegex(ValueError, "matching VERSION"):
                metadata.check_version(self.root, ref)
        for version in ("01.2.3", "1.02.3", "1.2.3\n1.2.4", " 1.2.3", "1.2"):
            with self.subTest(version=version):
                self.write("VERSION", version)
                with self.assertRaisesRegex(ValueError, "one Oort SemVer"):
                    metadata.read_version(self.root)

    def test_shared_alpha_and_beta_tags_match_version_and_dated_notes(self):
        for suffix in ("alpha.1", "beta.2", "rc.3"):
            version = f"0.6.0-{suffix}"
            with self.subTest(version=version):
                self.write("VERSION", f"{version}\n")
                self.write("CHANGELOG.md", f"## {version} — 2026-11-29\n\n- A change.\n")
                metadata.check_version(self.root, f"refs/tags/v{version}")

    def test_stable_tag_requires_one_valid_dated_changelog_section_with_notes(self):
        self.write("CHANGELOG.md", "## Unreleased\n\n- A change.\n")
        metadata.check_version(self.root, "refs/heads/main")
        expected = "refs/tags/v1.2.3"
        invalid = ("## Unreleased\n\n- A change.\n",
                   "## 1.2.3 — 2026-02-30\n\n- A change.\n",
                   "## 1.2.3 — 2026-11-29\n\n### Added\n<!-- not release notes -->\n## 1.2.2\n- Old.\n",
                   "## 1.2.3 — 2026-11-29\n- First.\n## 1.2.3 — 2026-11-30\n- Second.\n")
        for text in invalid:
            with self.subTest(text=text):
                self.write("CHANGELOG.md", text)
                with self.assertRaisesRegex(ValueError, "CHANGELOG.md"):
                    metadata.check_version(self.root, expected)
        self.write("CHANGELOG.md", "## Unreleased\n\n## [1.2.3] — 2026-11-29\n\n### Added\n- A change.\n")
        metadata.check_version(self.root, expected)

    # A release could rebuild against a moving or incomplete engine revision instead of the certified commit.
    def test_engine_pin_refuses_an_abbreviated_commit(self):
        self.assertEqual(metadata.engine_commit(self.root), self.pin)
        self.write(metadata.ENGINE_PIN, json.dumps({"commit": self.pin[:7], "repository": self.repo}))
        with self.assertRaisesRegex(ValueError, "expected a full SHA"):
            metadata.engine_commit(self.root)

    def test_pin_hash_not_duplicated_outside_source_or_history(self):
        self.write("docs/history/note.md", self.pin)
        metadata.check_version(self.root, "")
        self.write("notes.md", f"Pin `{self.pin[:8]}`.")
        with self.assertRaisesRegex(ValueError, "notes.md"):
            metadata.check_version(self.root, "")

    def test_pc_manifests_follow_version_without_touching_dependency_versions(self):
        pc_version.generate(self.root, check=True)  # no PC app on a Mac-only checkout
        self.write("VERSION", "0.6.0-alpha.1\n")
        companion = self.write(pc_version.COMPANION,
                               'class Companion {\n    public static let version = "0.1.0-alpha.3" // Generated.\n}\n')
        config = self.write(f"{pc_version.PC}/tauri.conf.json", '{\n  "version": "0.1.0-alpha.3"\n}\n')
        cargo = self.write(f"{pc_version.PC}/Cargo.toml",
                           '[package]\nname = "oort-desktop"\nversion = "0.1.0-alpha.3"\n'
                           '[dependencies]\nother = "0.1.0-alpha.3"\n')
        lock = self.write(f"{pc_version.PC}/Cargo.lock",
                          '[[package]]\nname = "oort-desktop"\nversion = "0.1.0-alpha.3"\n\n'
                          '[[package]]\nname = "other"\nversion = "0.1.0-alpha.3"\n')
        with self.assertRaisesRegex(ValueError, "VERSION does not match"):
            pc_version.generate(self.root, check=True)
        pc_version.generate(self.root, check=False)
        pc_version.generate(self.root, check=True)
        self.assertIn('public static let version = "0.6.0-alpha.1" // Generated.', companion.read_text())
        self.assertIn('"version": "0.6.0-alpha.1"', config.read_text())
        self.assertIn('name = "oort-desktop"\nversion = "0.6.0-alpha.1"', cargo.read_text())
        self.assertIn('other = "0.1.0-alpha.3"', cargo.read_text())
        self.assertIn('name = "other"\nversion = "0.1.0-alpha.3"', lock.read_text())

    def test_only_release_workflow_can_write_a_release(self):
        self.write("scripts/release", 'codesign --verify "$APP"\n')
        self.write(".github/workflows/release.yml", "run: gh release create --draft\n")
        check = self.write(".github/workflows/ci.yml",
                           "uses: actions/upload-artifact@v7\n"
                           "run: curl https://github.com/fixture/app/releases/download/v1/example\n")
        metadata.check_release(self.root)
        for line in ("run: gh release upload v1 example", "run: gh api repos/fixture/app/releases",
                     "uses: softprops/action-gh-release@v2", "  contents: write", "permissions: write-all"):
            with self.subTest(line=line):
                check.write_text(line + "\n")
                with self.assertRaisesRegex(ValueError, "only release.yml"):
                    metadata.check_release(self.root)
        check.unlink()
        action = self.write(".github/actions/fixture/action.yml", "run: gh release upload v1 example\n")
        with self.assertRaisesRegex(ValueError, "only release.yml"):
            metadata.check_release(self.root)
        action.unlink()
        for line in ("git push origin HEAD", "gh release create"):
            self.write("scripts/release", line + "\n")
            with self.assertRaisesRegex(ValueError, "must not publish"):
                metadata.check_release(self.root)

    def test_verifies_version_exact_pin_and_private_keys_in_packaged_plist(self):
        plist = self.write("Fixture.app/Contents/Info.plist", "")
        app = plist.parent.parent
        valid = {"CFBundleShortVersionString": "1.2.3", "NXLibraryRelease": True,
                 "NXLibraryEngineRepository": self.repo, "NXLibraryEngineCommit": self.pin}
        plist.write_bytes(plistlib.dumps(valid))
        with contextlib.redirect_stdout(io.StringIO()) as proof:
            metadata.verify_app(self.root, app, public=True)
        self.assertIn("1.2.3 / " + self.pin, proof.getvalue())
        for key, wrong in (("CFBundleShortVersionString", "1.2.4"), ("NXLibraryRelease", False),
                           ("NXLibraryEngineRepository", "https://github.com/other/nxnative"),
                           ("NXLibraryEngineCommit", "f" * 40), ("NXLibraryDevelopmentProfile", True),
                           ("ArcaneGoogleClientSecret", "synthetic")):
            with self.subTest(key=key):
                plist.write_bytes(plistlib.dumps(valid | {key: wrong}))
                with self.assertRaises(ValueError):
                    metadata.verify_app(self.root, app, public=True)

        plist.write_bytes(plistlib.dumps(valid))
        newer = "b" * 40
        self.write(metadata.ENGINE_PIN, json.dumps({"commit": newer, "repository": self.repo}))
        with self.assertRaisesRegex(ValueError, "NXLibraryEngineCommit"):
            metadata.verify_app(self.root, app, public=True)
        plist.write_bytes(plistlib.dumps(valid | {"NXLibraryEngineCommit": newer}))
        with contextlib.redirect_stdout(io.StringIO()) as proof:
            metadata.verify_app(self.root, app, public=True)
        self.assertIn("1.2.3 / " + newer, proof.getvalue())

    def test_notes_line_carries_xcode_engine_and_the_macos_the_app_declares(self):
        self.write(metadata.TOOLCHAIN, '    minimumXcode: "27.2",\n')
        self.write(metadata.BUILD_SCRIPT, 'set -euo pipefail\nMIN_MACOS="26.0"\n<key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>\n')
        self.assertEqual(metadata.notes_line(self.root),
                         f"<!-- nxlibrary-requires xcode=27.2 engine={self.pin} macos=26.0 -->")
        self.write(metadata.BUILD_SCRIPT, 'MIN_MACOS="26.0"\nMIN_MACOS="27"\n')
        with self.assertRaisesRegex(ValueError, "MIN_MACOS"):
            metadata.notes_line(self.root)
        self.write(metadata.BUILD_SCRIPT, 'MIN_MACOS="latest"\n')
        with self.assertRaisesRegex(ValueError, "MIN_MACOS"):
            metadata.notes_line(self.root)

    def test_the_real_notes_line_matches_the_info_plist_source(self):
        self.assertRegex(metadata.notes_line(ROOT), r" macos=[0-9]+(\.[0-9]+){0,2} -->$")
        self.assertIn("<key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>",
                      (ROOT / metadata.BUILD_SCRIPT).read_text())

    def test_local_release_has_no_publish_argument_and_refuses_dirty_tree(self):
        script = self.write("scripts/release", (ROOT / "scripts/release").read_text())
        result = subprocess.run(["bash", str(script), "--publish"], capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("usage:", result.stderr)
        fake_uname = self.write("bin/uname", "#!/bin/sh\nprintf 'Darwin\\n'\n")
        fake_uname.chmod(0o755)
        env = os.environ | {"PATH": f"{fake_uname.parent}:{os.environ['PATH']}"}
        result = subprocess.run(["bash", str(script)], capture_output=True, text=True, env=env)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("working tree has changes", result.stderr)

    def test_tag_preflight_checks_committed_notes_without_packaging_or_writing_tag(self):
        for name in ("release", "release_metadata.py"):
            self.write(f"scripts/{name}", (ROOT / "scripts" / name).read_text())
        self.write("CHANGELOG.md", "## 1.2.3 — 2026-11-29\n- A change.\n")
        self.git("add", ".")
        self.git("-c", "commit.gpgsign=false", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                 "commit", "-qm", "Fixture")
        command = ["bash", "scripts/release", "--check-tag", "v1.2.3"]
        result = subprocess.run(command, cwd=self.root, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("dated CHANGELOG.md verified", result.stdout)
        self.assertEqual(self.git("tag", "--list").stdout, "")
        self.assertFalse((self.root / "work").exists())
        self.write("CHANGELOG.md", "## Unreleased\n- A change.\n")
        result = subprocess.run(command, cwd=self.root, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("working tree has changes", result.stderr)

    def test_packaging_rejects_engine_not_on_a_public_branch(self):
        self.write("scripts/release", (ROOT / "scripts/release").read_text())
        self.write("scripts/release_metadata.py", (ROOT / "scripts/release_metadata.py").read_text())
        self.write(metadata.TOOLCHAIN, '    minimumXcode: "27.2",\n')
        self.write(metadata.BUILD_SCRIPT, 'MIN_MACOS="26.0"\n')
        self.write("scripts/check_publication.py", "")
        self.write(".gitignore", "/work/\n/bin/\n")
        self.write("work/Runtime/.fixture", "")
        for name, body in {"uname": "echo Darwin", "git": """case "$*" in
  *' clone '*) mkdir checkout ;;
  *' for-each-ref '*) : ;;
  *) exec "$REAL_GIT" "$@" ;;
esac"""}.items():
            tool = self.write(f"bin/{name}", f"#!/bin/sh\n{body}\n")
            tool.chmod(0o755)
        self.git("add", ".")
        self.git("-c", "commit.gpgsign=false", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                 "commit", "-qm", "Fixture")
        env = os.environ | {"PATH": f"{self.root / 'bin'}:{os.environ['PATH']}", "REAL_GIT": shutil.which("git")}
        result = subprocess.run(["bash", "scripts/release"], cwd=self.root, env=env, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("must be reachable from a public branch", result.stderr)
