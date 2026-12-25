"""What the Windows installer and the Linux launcher entry say, in the languages of the app."""
import json
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
HOST = ROOT / "apps/pc/src-tauri"
sys.path.insert(0, str(ROOT / "scripts"))
from check_localizations import LANGUAGES

# NSIS's own names (Contrib/Language files), and the freedesktop locales.
NSIS = {"en": "English", "fr": "French", "de": "German", "es": "Spanish", "it": "Italian", "pt-BR": "PortugueseBR", "zh-Hans": "SimpChinese"}
DESKTOP = {"fr": "fr", "de": "de", "es": "es", "it": "it", "pt-BR": "pt_BR", "zh-Hans": "zh_CN"}


class InstallerChecks(unittest.TestCase):
    def setUp(self):
        self.bundle = json.loads((HOST / "tauri.conf.json").read_text(encoding="utf-8"))["bundle"]

    def test_the_windows_installer_has_the_seven_languages_and_asks_nothing(self):
        nsis = self.bundle["windows"]["nsis"]
        self.assertEqual(sorted(nsis.get("languages", [])), sorted(NSIS[language] for language in LANGUAGES))
        self.assertEqual(nsis["languages"][0], "English", "the one taken when Windows speaks another language")
        self.assertFalse(nsis.get("displayLanguageSelector", False))

    def test_the_linux_entry_keeps_its_name_and_says_what_it_is_in_the_seven_languages(self):
        entry = (HOST / self.bundle["linux"]["deb"]["desktopTemplate"]).read_text(encoding="utf-8")
        self.assertEqual(re.findall(r"(?m)^Name.*$", entry), ["Name={{name}}"])
        self.assertEqual(re.findall(r"(?m)^Comment=.*$", entry), ["Comment={{comment}}"], "English, from shortDescription")
        said = dict(re.findall(r"(?m)^Comment\[(\w+)\]=(.+)$", entry))
        self.assertEqual(sorted(said), sorted(DESKTOP[language] for language in LANGUAGES if language != "en"))
        self.assertEqual(len(set(said.values()) | {self.bundle["shortDescription"]}), len(LANGUAGES), "each in its own words")
        # What Tauri's own entry holds and this one replaces.
        for line in ("[Desktop Entry]", "Categories={{categories}}", "Exec={{exec}}", "StartupWMClass={{exec}}", "Icon={{icon}}", "Terminal=false", "Type=Application"):
            self.assertIn(line, entry.splitlines())


if __name__ == "__main__":
    unittest.main()
