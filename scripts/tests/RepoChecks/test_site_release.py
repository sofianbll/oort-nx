import contextlib
import io
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import patch
from xml.etree import ElementTree

from support import ROOT

sys.path.insert(0, str(ROOT / "scripts"))
import site_release as site

BODY = """## En français

Basé sur Arcane 0.2.1.

### Améliorations

- Le [moteur](https://example.com/x) **change**.

### Correctifs

- Un `jeu` repart.
- Un autre.

### À savoir

Pas essayé avec un vrai jeu.

## In English

Based on Arcane 0.2.1.

### Changed

- The [engine](https://example.com/x) **changes**.

### Fixed

- A `game` starts again.
- Another one.

### Known limits

Not tried with a real game.

<!-- nxlibrary-requires xcode=27.2 engine=abc macos=26.0 -->
"""
NOTICE_BODY = BODY.replace(
    "### Améliorations",
    "### Mise à jour à la main\n\nCopie 0.6.1 : télécharge sur https://example.com/latest.\n\n### Améliorations",
).replace(
    "### Changed",
    "### Update by hand\n\nCopy 0.6.1: download at https://example.com/latest.\n\n### Changed",
)


class SiteReleaseTests(unittest.TestCase):
    def test_notes_are_grouped_and_stripped_of_markdown(self):
        notes = site.parse_notes(BODY)
        self.assertEqual(notes["fr"]["better"], ["Le moteur change."])
        self.assertEqual(notes["fr"]["fixed"], ["Un jeu repart.", "Un autre."])
        self.assertEqual(notes["fr"]["know"], ["Pas essayé avec un vrai jeu."])
        self.assertEqual(notes["en"]["fixed"], ["A game starts again.", "Another one."])
        self.assertEqual(notes["en"]["new"], [])
        self.assertNotIn("nxlibrary", repr(notes), "the compatibility line is never shown on the site")
        self.assertNotIn("macos", repr(notes))

    def test_the_short_summary_is_not_read_as_changes(self):
        fr_summary = "### En bref\n\n#### Corrigé\n\n- Un jeu repart.\n\n### Améliorations"
        en_summary = "### In short\n\n#### Fixed\n\n- A game starts again.\n\n### Changed"
        body = BODY.replace("### Améliorations", fr_summary).replace("### Changed", en_summary)
        self.assertEqual(site.parse_notes(body), site.parse_notes(BODY),
                         "a summary adds no change and does not hide the sections after it")

    def test_the_update_by_hand_notice_is_shown_open_with_its_link(self):
        notes = site.parse_notes(NOTICE_BODY)
        self.assertEqual(notes["fr"]["better"], ["Le moteur change."], "the notice is not a change")
        out = site.notes_html(notes["fr"], {"new": "N", "better": "B", "fixed": "F"}, 4, "Pas encore essayé")
        self.assertTrue(out.startswith('<p class="hand">'), "above the groups, outside the fold")
        self.assertIn('<a href="https://example.com/latest">https://example.com/latest</a>.', out)
        self.assertNotIn("télécharge", out.split("<details")[1], "and not repeated in the fold")

    def test_release_updates_atom_and_keeps_the_published_guides(self):
        atom = "http://www.w3.org/2005/Atom"
        card = (
            '<article class="rel" id="v-0.6.2"><div><header><span class="tag now">Latest</span>'
            '<p class="ttl">Oort NX</p></header>'
            '<section class="grp"><h4>New</h4></section><section class="grp"><h4>Better</h4></section>'
            '<section class="grp"><h4>Fixed</h4></section><div class="files">Downloads</div></div></article>'
        )
        page = card + '<nav class="pn"><a class="pv" href="../0.6.1/"><em>Older</em><strong>0.6.1</strong><span>Oort NX</span></a><span></span></nav>'
        feed = (
            f'<feed xmlns="{atom}"><title>Oort NX</title><id>urn:oort:feed</id><updated>2026-12-09T12:00:00Z</updated>'
            '<author><name>Oort NX</name></author><entry><title>Oort NX 0.6.2</title>'
            '<id>urn:oort:0.6.2</id><updated>2026-12-09T12:00:00Z</updated>'
            '<content type="html">&lt;p&gt;Previous release&lt;/p&gt;</content></entry></feed>'
        )
        release = {"draft": False, "prerelease": False, "published_at": "2026-12-12", "assets": [], "body": NOTICE_BODY}
        with TemporaryDirectory() as folder:
            root = Path(folder)
            for base in (root, root / "en"):
                old = base / "versions/0.6.2"
                old.mkdir(parents=True)
                (base / "index.html").write_text(card)
                (old / "index.html").write_text(page)
                (old.parent / "0.6.1").mkdir()
                (old.parent / "0.6.1/index.html").write_text('<a class="nv" href="../0.6.2/"><em>Newer</em></a>')
                (base / "feed.xml").write_text(feed)
            (root / "sitemap.xml").write_text("<urlset/>")
            published_docs = (
                "guides/index.html", "en/guides/index.html", "_astro/guide.js",
                "pagefind/metadata.json", "guides.css", "guides.js",
            )
            doc_bytes = b"https://oortnx.web.app/versions/0.6.2/"
            for name in published_docs:
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(doc_bytes)

            with patch.object(sys, "argv", ["site_release.py", folder, "v0.6.3"]), \
                 patch.object(site, "gh_json", return_value=release), \
                 patch.object(site.subprocess, "run", return_value=SimpleNamespace(stdout=page)):
                site.main()

            for name in published_docs:
                with self.subTest(published_doc=name):
                    self.assertEqual((root / name).read_bytes(), doc_bytes)

            for filename, notice, change in (
                ("feed.xml", "Copie 0.6.1 : télécharge sur", "Le moteur change."),
                ("en/feed.xml", "Copy 0.6.1: download at", "The engine changes."),
            ):
                with self.subTest(feed=filename):
                    entries = ElementTree.parse(root / filename).findall(f"{{{atom}}}entry")
                    self.assertEqual([entry.findtext(f"{{{atom}}}id") for entry in entries],
                                     ["urn:oort:0.6.3", "urn:oort:0.6.2"])
                    content = entries[0].find(f"{{{atom}}}content[@type='html']")
                    self.assertIn(notice, content.text)
                    self.assertIn('<a href="https://example.com/latest">https://example.com/latest</a>.', content.text)
                    self.assertIn(change, content.text)
                    self.assertIn("Downloads", content.text)
                    self.assertEqual(entries[1].findtext(f"{{{atom}}}content"), "<p>Previous release</p>")

    def test_a_title_indented_after_the_summary_is_not_swallowed_silently(self):
        body = BODY.replace("### Améliorations", "### En bref\n\n- Un.\n\n ### Améliorations")
        with self.assertRaises(SystemExit):
            site.parse_notes(body)

    def test_notes_with_no_change_stop_the_run(self):
        body = BODY.replace("### Améliorations", "### En bref\n\n").replace("### Changed", "### In short\n\n")
        body = "\n".join(line for line in body.splitlines() if not line.startswith("- "))
        with self.assertRaises(SystemExit):
            site.parse_notes(body)

    def test_an_unknown_section_stops_the_run(self):
        with self.assertRaises(SystemExit):
            site.parse_notes(BODY.replace("### Changed", "### Surprise"))

    def test_languages_must_agree(self):
        with self.assertRaises(SystemExit):
            site.parse_notes(BODY.replace("- Another one.\n", ""))

    # The download site could treat an unpublished or prerelease version as the latest stable version.
    def test_site_refuses_drafts_and_prereleases_even_with_a_stable_tag(self):
        with TemporaryDirectory() as folder:
            page = '<article class="rel" id="v-1.2.3"><span class="tag now">Latest</span></article>'
            (Path(folder) / "index.html").write_text(page)
            release = {"draft": False, "prerelease": False, "published_at": "2026-01-01T00:00:00Z"}
            with patch.object(sys, "argv", ["site_release.py", folder, "v1.2.3"]), \
                    patch.object(site, "gh_json", return_value=release), patch.object(site, "finish") as finish, \
                    contextlib.redirect_stdout(io.StringIO()):
                site.main()
                finish.assert_called_once_with(Path(folder), [])
                finish.reset_mock()
                for flag in ("draft", "prerelease"):
                    with self.subTest(flag=flag), patch.dict(release, {flag: True}), \
                            contextlib.redirect_stderr(io.StringIO()) as stderr:
                        with self.assertRaises(SystemExit) as stopped:
                            site.main()
                        self.assertEqual(stopped.exception.code, 1)
                        self.assertIn("it does not become the latest", stderr.getvalue())
                finish.assert_not_called()

    def test_notes_html_numbers_items_across_groups(self):
        sec = site.parse_notes(BODY)["fr"]
        html = site.notes_html(sec, {"new": "N", "better": "B", "fixed": "F"}, 4, "Fold")
        self.assertIn('<h4>B</h4>', html)
        self.assertNotIn('<h4>N</h4>', html)
        self.assertIn('data-i="2"', html)
        self.assertIn("<summary>Fold", html)

    def test_group_titles_come_from_a_card_that_has_all_three(self):
        def card(*titles):
            groups = "".join(f'<section class="grp"><h4>{t}</h4></section>' for t in titles)
            return f'<article class="rel" id="v-x">{groups}</article>'
        page = card("Better", "Fixed") + card("New", "Better", "Fixed")
        self.assertEqual(site.card_labels(page), {"new": "New", "better": "Better", "fixed": "Fixed"})
        with self.assertRaises(SystemExit):
            site.card_labels(card("Better", "Fixed"))

    def test_dates_follow_each_language(self):
        self.assertEqual(site.fmt_date("fr", "2026-12-05"), "5 décembre 2026")
        self.assertEqual(site.fmt_date("en", "2026-12-05"), "December 5, 2026")

    def test_bump_moves_current_values_and_keeps_alpha_links(self):
        c = site.Ctx()
        c.old, c.new, c.date = "0.6.0", "0.6.1", "2026-12-05"
        c.sha = [("aa", "bb")]
        c.size = [(60890624, 60933632)]
        c.sizes = {"Oort-NX-0.6.1.dmg": 60933632}
        text = ('<a href="x/v0.6.0/Oort-NX-0.6.0.dmg">Oort-NX-0.6.0.dmg · 61 Mo</a>'
                '<small data-size="60890624">60,89 Mo</small><button data-sha="aa"></button>'
                '<a href="v0.6.0-alpha.1/Oort-NX-0.6.0-alpha.1.dmg"></a><p class="st">0.6.0 · 30 novembre 2026</p>')
        out = site.make_bump(c)(text, "fr")
        self.assertIn("v0.6.1/Oort-NX-0.6.1.dmg", out)
        self.assertIn('data-size="60933632">60,93 Mo', out)
        self.assertIn('data-sha="bb"', out)
        self.assertIn("v0.6.0-alpha.1/Oort-NX-0.6.0-alpha.1.dmg", out)
        self.assertIn('<p class="st">0.6.1 · 5 décembre 2026</p>', out)

    def test_pages_call_themselves_oortnx_app(self):
        page = '<link rel="canonical" href="https://oortnx.web.app/en/guides/">Sitemap: https://oortnx.web.app/sitemap.xml'
        out = site.rehost(page)
        self.assertNotIn("web.app", out)
        self.assertEqual(site.rehost(out), out)
        self.assertIn("https://oortnx.app/en/guides/", out)

    def test_a_guide_notice_goes_when_the_versions_are_the_same(self):
        same = '<p class="ancien"><span>Ce guide décrit la 0.6.2. La 0.6.2 est sortie depuis.</span> <a href="x/">Voir</a></p>'
        older = same.replace("décrit la 0.6.2", "décrit la 0.5.0-beta.3")
        self.assertEqual(site.drop_current_notice("a" + same + "b"), "ab")
        self.assertEqual(site.drop_current_notice(older), older)


if __name__ == "__main__":
    unittest.main()
