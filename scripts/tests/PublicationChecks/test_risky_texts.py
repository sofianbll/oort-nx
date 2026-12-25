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

    # Buttons and messages of destructive dialogs that no word of the first list held.
    SHOWN = ("Free up space", "Unfollow", "PC: The program and the game’s file stay where they are.", "Your cloud copy and saves stay where they are.",
             "Oort NX won’t automatically add this game from the cloud again.",
             "The next build may start from the beginning. Game files and any installed app stay.",
             "You will enter them again to reconnect. Cloud files stay where they are.",
             "Your profile changes won’t be saved.", "The files on disk are not changed.",
             # These dialogs take their words or their buttons from a variable: `WORDS` names them.
             "Move app and build cache archives?",
             "Pause uploads on other Macs. Drive cannot lock both folders; uploads during or after the final check may be missed.",
             "Unsaved settings", "Review what will change before you save.",
             " This build cache is also used by %@; their next rebuilds may take longer too.")
    # Said after the fact, by no destructive dialog: only their words bring them.
    ANNOUNCED = ("%@ left your library", "The save of %@ could not be recovered")

    def test_what_a_destructive_dialog_shows_is_found_in_the_code_whatever_its_words(self):
        strings = json.loads(risky.CATALOG.read_text(encoding="utf-8"))["strings"]
        shown = risky.shown_by_destructive_dialogs(strings)
        for key in self.SHOWN:
            self.assertIn(key, shown)
        # No word of the list is in these; the dialog alone brings them.
        words = {key for key, _ in risky.listed(strings)}
        for key in ("Close %@?", "The change is made now.", "Import this save?"):
            self.assertNotIn(key, words)
            self.assertIn(key, dict(risky.listed(strings, shown)))

    def test_the_command_prints_those_texts_too(self):
        out = subprocess.run([sys.executable, str(ROOT / "scripts/list_risky_texts.py")], capture_output=True, text=True, check=True).stdout
        for key in (*self.SHOWN, *self.ANNOUNCED, "The change is made now."):
            self.assertIn(f"\n| {key} |", out)

    def test_a_dialog_is_read_whole_and_a_harmless_one_is_not(self):
        source = '''
        func ask() {
            // A comment (with a bracket and destructive: true
            app.confirm(title: text("Tidy up?"), message: "\\(name)\\n\\(text("It goes (for good)."))",
                        actionTitle: "Tidy", destructive: ["Tidy"]) { print("After") }
            app.confirm(title: "Play?", destructive: false) { }
        }
        let keys = [(.free, "Make room", .destructive), (.close, "Leave", .back)]
        '''
        found = risky.dialogs(source)
        self.assertEqual(len(found), 2, found)
        for text in ("Tidy up?", "It goes (for good).", '"Tidy"'):
            self.assertIn(text, found[0])
        self.assertIn("Make room", found[1])
        self.assertFalse(any("Play?" in call or "After" in call for call in found))
        page = "row(t('Drop it'), () => confirm(t('Drop %@?', name), t('It\\'s over.'), t('Drop'), run)); dialog(t('Hello'))"
        self.assertEqual(risky.dialogs(page, swift=False), ["(t('Drop %@?', name), t('It\\'s over.'), t('Drop'), run)"])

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
