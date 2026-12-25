import sys
import tempfile
import unittest
from pathlib import Path

from support import ROOT

sys.path.insert(0, str(ROOT / "scripts"))
import site_docs


def write(root, name, text=""):
    path = Path(root) / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


class SiteDocsTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.site, self.dist = Path(self.tmp.name, "site"), Path(self.tmp.name, "dist")
        write(self.site, "index.html", '<a href="guides/">Guides</a> <a href="aide/">Aide</a>')
        write(self.site, "aide/index.html", '<a href="../guides/mac/install/">Installer</a>')
        write(self.site, "guides/index.html")
        write(self.site, "guides/mac/install/index.html", "old")
        write(self.site, "guides/media/mac/dmg.webp", "old picture")
        write(self.site, "guides.css", "old")
        write(self.site, "sitemap.xml", "<urlset><url><loc>https://oortnx.app/</loc></url>"
                                        "<url><loc>https://oortnx.app/guides/mac/install/</loc></url></urlset>")
        write(self.dist, "guides/index.html", '<link rel="stylesheet" href="/_astro/a.css"><a href="mac/install/">Mac</a>')
        write(self.dist, "guides/mac/install/index.html", '<a href="/aide/">Aide</a> <a href="#download">1</a> <a href="https://example.com">x</a>')
        write(self.dist, "_astro/a.css", "")
        write(self.dist, "404.html", "the build's own")
        write(self.dist, "sitemap-index.xml", "the build's own")

    def tearDown(self):
        self.tmp.cleanup()

    def test_put_replaces_only_the_documentation(self):
        self.assertEqual(site_docs.put(self.site, self.dist), 3)
        self.assertEqual((self.site / "guides/mac/install/index.html").read_text()[:2], "<a")
        self.assertFalse((self.site / "guides/media").exists(), "the former pictures go with the former guides")
        self.assertFalse((self.site / "guides.css").exists())
        self.assertFalse((self.site / "404.html").exists(), "the site keeps its own 404 page")
        self.assertFalse((self.site / "sitemap-index.xml").exists())
        self.assertIn("Aide", (self.site / "index.html").read_text())
        self.assertEqual(site_docs.check(self.site), [])

    def test_a_build_writing_outside_the_documentation_changes_nothing(self):
        write(self.dist, "index.html", "a second home page")
        with self.assertRaises(SystemExit):
            site_docs.put(self.site, self.dist)
        self.assertEqual((self.site / "guides/mac/install/index.html").read_text(), "old")

    def test_check_finds_a_lost_address_and_a_broken_link(self):
        write(self.site, "sitemap.xml", "<urlset><url><loc>https://oortnx.app/guides/linux/</loc></url></urlset>")
        write(self.site, "aide/index.html", '<a href="../guides/nowhere/">x</a> <img src="/missing.png"> '
                                            '<meta http-equiv="refresh" content="0;url=/guides/gone/">')
        problems = site_docs.check(self.site)
        self.assertIn("sitemap.xml: https://oortnx.app/guides/linux/ has no page", problems)
        self.assertIn("aide/index.html: ../guides/nowhere/ leads nowhere", problems)
        self.assertIn("aide/index.html: /missing.png leads nowhere", problems)
        self.assertIn("aide/index.html: /guides/gone/ leads nowhere", problems)

    def test_check_accepts_existing_addresses(self):
        self.assertEqual(site_docs.check(self.site), [])

    def test_check_refuses_an_absent_or_empty_sitemap(self):
        message = "sitemap.xml is missing or empty: no address can be checked"
        without_sitemap = self.site.with_name("without-sitemap")
        write(without_sitemap, "index.html")
        with self.subTest(contents="missing"):
            self.assertEqual(site_docs.check(without_sitemap), [message])
        for contents in ("", "<urlset></urlset>"):
            with self.subTest(contents=contents):
                write(self.site, "sitemap.xml", contents)
                self.assertEqual(site_docs.check(self.site), [message])

    def test_check_refuses_empty_locations_even_alongside_valid_ones(self):
        for location in ("<loc></loc>", "<loc> \t\n </loc>", "<loc/>"):
            for other in ("", "<url><loc>https://oortnx.app/</loc></url>"):
                with self.subTest(location=location, other=other):
                    write(self.site, "sitemap.xml", f"<urlset>{other}<url>{location}</url></urlset>")
                    self.assertEqual(site_docs.check(self.site), ["sitemap.xml: empty <loc>"])


if __name__ == "__main__":
    unittest.main()
