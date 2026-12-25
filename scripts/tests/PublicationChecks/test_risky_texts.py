import json
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts"))
import list_risky_texts as risky
from check_localizations import LANGUAGES


def entry(**texts):
    return {"localizations": {lang: {"stringUnit": {"state": "translated", "value": text}} for lang, text in texts.items()}}


class RiskyTextChecks(unittest.TestCase):
    def test_the_known_removals_are_listed_in_the_seven_languages(self):
        listed = dict(risky.listed(json.loads(risky.CATALOG.read_text(encoding="utf-8"))["strings"]))
        # Said without the word: the game leaves, the covers go, a backup takes the place of the save.
        for said in ("%@ leaves your library", "Covers and descriptions found online leave this computer", "Restore this backup?", "PC: Put it away"):
            self.assertTrue(any(key.startswith(said) or any(text.startswith(said) for text in texts["en"]) for key, texts in listed.items()), said)
        # The Chinese button that once said "Collapse", then texts that remove, delete or lose something.
        self.assertEqual(listed["Remove"]["zh-Hans"], ["移除"])
        for key in ("Remove", "Delete", "PC: Anything not saved in the game is lost.", "PC: Changes you did not save are lost."):
            self.assertEqual(list(listed[key]), list(LANGUAGES), key)
            self.assertTrue(all(all(texts) for texts in listed[key].values()), key)

    def test_a_text_is_found_by_its_english_or_its_french(self):
        strings = {"Erase it": entry(en="Erase it", fr="Tout enlever"), "Put it away": entry(en="Put it away", fr="Retirer"),
                   "Game closed": entry(en="Game closed", fr="Jeu fermé"), "Play": entry(en="Play", fr="Jouer")}
        self.assertEqual([key for key, _ in risky.listed(strings)], ["Erase it", "Put it away"])

    def test_each_plural_form_is_listed(self):
        forms = {"one": {"stringUnit": {"value": "Delete %lld file"}}, "other": {"stringUnit": {"value": "Delete %lld files"}}}
        strings = {"Delete %lld files": {"localizations": {"en": {"variations": {"plural": forms}}}}}
        texts = dict(risky.listed(strings))["Delete %lld files"]
        self.assertEqual(texts["en"], ["Delete %lld file", "Delete %lld files"])
        self.assertEqual(texts["de"], [], "a missing translation shows as missing")

    def test_the_command_writes_a_table_to_read(self):
        out = subprocess.run([sys.executable, str(ROOT / "scripts/list_risky_texts.py")], capture_output=True, text=True, check=True).stdout
        self.assertIn("| Key | " + " | ".join(LANGUAGES) + " |", out)
        self.assertRegex(out, r"(?m)^\| Remove \| Remove \|.*\| 移除 \|$")


if __name__ == "__main__":
    unittest.main()
