import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest


ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "site/source"))
from releases import read_releases
import contenu


class SiteTests(unittest.TestCase):
    def test_installer_pairs_each_download_with_its_metadata(self):
        packages = [("mac", ".dmg"), ("mac", ".zip"), ("windows", "-x64-setup.exe"),
                    ("windows", "-arm64-setup.exe"), ("linux", "-x64.deb"), ("linux", "-x64.AppImage")]
        files = [dict(p=platform, name=f"Oort-NX-0.6.0{suffix}", size=n * 1_000_000, sha=f"{n:064x}")
                 for n, (platform, suffix) in enumerate(packages, start=1)]
        release = dict(v="0.6.0", slug="0.6.0", date="2026-11-30", tag="v0.6.0", repo="sofianbll/oort-nx",
                       platforms=["mac", "windows", "linux"], files=files)
        try:
            contenu.load_releases([release])
            for lang in ("fr", "en"):
                html = contenu.installer(lang)
                for file in files:
                    with self.subTest(lang=lang, name=file["name"]):
                        panel = html.split(f'id="d-{file["p"]}"', 1)[1].split('role="tabpanel"', 1)[0]
                        rows = [item for item in re.findall(r"<li>(.*?)</li>", panel)
                                if contenu.asset(release, file) in item]
                        self.assertEqual(len(rows), 1, "Each download needs a row with its own metadata")
                        [row] = rows
                        self.assertIn(file["name"], row)
                        self.assertIn(f'data-size="{file["size"]}"', row)
                        self.assertIn(f'data-sha="{file["sha"]}"', row)
                        self.assertIn(f'<code>{file["sha"]}</code>', row)
                self.assertIn("Windows x64", html)
                self.assertIn("Windows ARM64", html)
        finally:
            contenu.load_releases([])

    def test_render_and_check_from_clean_sources(self):
        with TemporaryDirectory() as scratch:
            out = Path(scratch) / "site"
            command = [sys.executable, ROOT / "scripts/generate", "site", "--output", out]
            subprocess.run(command, check=True, capture_output=True)
            self.assertTrue((out / "versions/0.5.0-beta.4/index.html").is_file())
            self.assertTrue((out / "en/guides/index.html").is_file())
            subprocess.run(command + ["--check"], check=True, capture_output=True)
            (out / "feed.xml").write_text("edited", encoding="utf-8")
            self.assertNotEqual(subprocess.run(command + ["--check"], capture_output=True).returncode, 0)

    def test_published_assets_and_notes_use_tagged_sources(self):
        with TemporaryDirectory() as scratch:
            root = Path(scratch)

            def git(*args):
                subprocess.run(["git", *args], cwd=root, check=True, capture_output=True)

            git("init")
            (root / "VERSION").write_text("0.6.0\n", encoding="utf-8")
            (root / "CHANGELOG.md").write_text(
                "## Unreleased\n\n- Not shipped\n\n## 0.6.0 — 2026-11-29\n\n"
                "### Added\n\n- **A shipped feature.**\n",
                encoding="utf-8",
            )
            git("add", "VERSION", "CHANGELOG.md")
            git("-c", "commit.gpgsign=false", "-c", "user.name=Tests", "-c", "user.email=test@example.org",
                "commit", "-m", "Fixture")
            git("tag", "v0.6.0")
            (root / "VERSION").write_text("0.7.0\n", encoding="utf-8")
            digest = hashlib.sha256(b"test").hexdigest()
            release = {
                "tag_name": "v0.6.0", "draft": False, "published_at": "2026-11-29T10:00:00Z",
                "body": "## En français\n\n### Nouveautés\n\n- Une nouveauté.\n\n"
                        "## In English\n\n- Not the changelog.",
                "assets": [{"name": name, "size": 1, "digest": f"sha256:{digest}", "state": "uploaded"}
                           for name in ("Oort-NX-0.6.0.zip", "Oort-NX-Linux-0.6.0-x64.AppImage",
                                        "Oort-NX-0.6.0.dmg", "Oort-NX-Linux-0.6.0-x64.deb", "SHA256SUMS")],
            }
            data = [release, {**release, "tag_name": "v0.7.0", "draft": True}]
            [result] = read_releases(root, data, "v0.6.0")
            self.assertEqual(result["v"], "0.6.0")
            self.assertEqual(result["notes"]["en"]["new"], ["A shipped feature."])
            self.assertEqual(result["notes"]["fr"]["new"], ["Une nouveauté."])
            self.assertEqual(result["files"][0]["sha"], digest)
            self.assertEqual(result["platforms"], ["mac", "linux"])
            self.assertEqual([Path(f["name"]).suffix for f in result["files"]],
                             [".dmg", ".zip", ".deb", ".AppImage"])
            self.assertEqual(read_releases(root, [{"tag_name": "v0.5.0-beta.4", "draft": False}]), [])
            with self.assertRaises(ValueError):
                read_releases(root, data, "v0.7.0")
            with self.assertRaises(ValueError):
                read_releases(root, [{**release, "assets": [{**release["assets"][0], "digest": None}]}])
            with self.assertRaises(ValueError):
                read_releases(root, [{**release, "tag_name": "v0.6.1"}])

    def test_preview_renders_a_draft_without_inventing_asset_metadata(self):
        with TemporaryDirectory() as scratch:
            root = Path(scratch)
            notes = root / "notes.md"
            notes.write_text("## En français\n\n- Correction.\n\n## In English\n\n- Fix.\n", encoding="utf-8")
            out = root / "site"
            subprocess.run([sys.executable, ROOT / "scripts/generate", "site", "--preview", "0.6.0-alpha.1",
                            notes, "--output", out], check=True, capture_output=True)
            for prefix, note, draft in (("", "Correction.", "Brouillon"), ("en/", "Fix.", "Draft")):
                page = (out / prefix / "versions/0.6.0-alpha.1/index.html").read_text()
                self.assertIn(draft, page)
                self.assertIn(note, page)
                self.assertNotIn('data-sha=', page)
                self.assertIn("/download/v0.6.0-alpha.1/Oort-NX-Windows-0.6.0-alpha.1-arm64-setup.exe", page)
                self.assertIn("/download/v0.6.0-alpha.1/Oort-NX-Linux-0.6.0-alpha.1-x64.AppImage", page)
