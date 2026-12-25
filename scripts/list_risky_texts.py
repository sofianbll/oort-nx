#!/usr/bin/env python3
"""List the texts that remove, delete or lose something, in the seven languages, to read one by one before a release.

A text is listed when its English or its French holds one of the words below: it lists too much rather than too little.
usage: list_risky_texts.py > texts.md
"""
import json
import re

from check_localizations import LANGUAGES
from names import ROOT

CATALOG = ROOT / "core/OortLibrary/Resources/Localizable.xcstrings"
ENGLISH = re.compile(r"\b(?:delet|remov|eras|discard|los[et]|losing|trash|uninstall|clear|replac|overwrit|forget|reset|empty|"
                     r"disconnect|cancel|wipe|undo|without saving|put away|restor|gone\b|quitting stops|"
                     r"back to (?:its|their|the) defaults|leaves? (?:your|the) library|leaves? this computer)\w*", re.IGNORECASE)
FRENCH = re.compile(r"\b(?:supprim|retir|perd|effac|corbeille|désinstall|vide|remplac|écras|oubli|annul|réinitialis|"
                    r"abandonn|déconnect|sans enregistrer)\w*", re.IGNORECASE)


def texts(item, language):
    """The text in this language, or each of its plural forms; none when it is missing."""
    entry = item.get("localizations", {}).get(language, {})
    forms = entry.get("variations", {}).get("plural", {}).values() if "variations" in entry else [entry]
    return [form["stringUnit"]["value"] for form in forms if "stringUnit" in form]


def listed(strings):
    for key, item in sorted(strings.items()):
        found = {language: texts(item, language) for language in LANGUAGES}
        if ENGLISH.search(" ".join([key, *found["en"]])) or FRENCH.search(" ".join(found["fr"])):
            yield key, found


def main():
    def cell(text):
        return text.replace("|", "\\|").replace("\n", "<br>")
    rows = list(listed(json.loads(CATALOG.read_text(encoding="utf-8"))["strings"]))
    print(f"{len(rows)} texts remove, delete or lose something, or say that nothing is lost.\n")
    print("| Key | " + " | ".join(LANGUAGES) + " |\n|" + "---|" * (len(LANGUAGES) + 1))
    for key, found in rows:
        print("| " + " | ".join([cell(key), *(cell(" / ".join(found[language])) or "**missing**" for language in LANGUAGES)]) + " |")


if __name__ == "__main__":
    main()
