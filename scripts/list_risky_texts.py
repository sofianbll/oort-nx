#!/usr/bin/env python3
"""List the texts that remove, delete or lose something, in the seven languages, to read one by one before a release.

A text is listed for either of two reasons, too many rather than too few:
- the code shows it in a dialog whose button is destructive: title, message and buttons, whatever their words;
- its English or its French holds one of the words below, or says what stays.
usage: list_risky_texts.py > texts.md
"""
import json
import re

from check_localizations import LANGUAGES
from names import ROOT

CATALOG = ROOT / "core/OortLibrary/Resources/Localizable.xcstrings"
ENGLISH = re.compile(r"\b(?:delet|remov|eras|discard|los[et]|losing|trash|uninstall|clear|replac|overwrit|forget|reset|empty|"
                     r"disconnect|cancel|wipe|undo|without saving|put away|restor|gone\b|quitting stops|free up|unfollow|"
                     r"back to (?:its|their|the) defaults|(?:leaves?|left) (?:your|the) library|leaves? this computer|"
                     r"won[’']t be saved|won[’']t automatically|not saved|start from the beginning|stays?\b|kept\b|"
                     r"could not be recovered|unchanged|not changed)\w*", re.IGNORECASE)
FRENCH = re.compile(r"\b(?:supprim|retir|perd|effac|corbeille|désinstall|vide|remplac|écras|oubli|annul|réinitialis|"
                    r"abandonn|déconnect|sans enregistrer)\w*", re.IGNORECASE)

SOURCES = (("apps/mac/OortMac", "*.swift"), ("core", "*.swift"), ("engines", "*.swift"), ("apps/pc/companion", "*.swift"), ("apps/pc/ui", "*.js"))
STRING = re.compile(r'"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'')
COMMENT = re.compile(r"//[^\n]*")
# A destructive button in Swift; on the PC page `confirm` always draws one.
SWIFT_MARK = re.compile(r"\bdestructive:(?!\s*(?:false\b|Bool\b|Set<))|\.destructive\b|\bquestion: \.init\(")
PAGE_MARK = re.compile(r"(?<!const )\bconfirm\(")
# Where a dialog that takes its words from a variable gets them: the whole declaration is read. Add a new one here; one
# that was renamed or moved stops the script.
MAC = "apps/mac/OortMac/"
WORDS = (("core/OortLibrary/Details/GameOptionsPresentation.swift", "struct GameRemovalCopy"),
         ("core/OortLibrary/Selene/MenuSelectionModel.swift", "var confirmation:"),
         ("core/OortLibrary/Settings/SettingsReset.swift", "func question("),
         ("engines/nxnative/NxnativeAdapter/Saves/SavePresentation.swift", "func restoreMessage("),
         ("engines/nxnative/NxnativeAdapter/Saves/SavePresentation.swift", "func importSummary("),
         (MAC + "ViewModels/AppViewModel+GameFiles.swift", "func sourceRemovalSummary("),
         (MAC + "ViewModels/GameInboxModel.swift", "func confirmation("),
         (MAC + "ViewModels/PortingModel+StopQuestions.swift", "func quitDialogCopy("),
         (MAC + "Views/GameOptions/CheatsPanel.swift", "func confirmCopy("),
         (MAC + "Views/GameOptions/GameOptionsView+Confirmation.swift", "func confirmCopy("),
         (MAC + "Views/Settings/CloudSetupAssistant.swift", "var question:"),
         (MAC + "Views/Settings/SettingsPortingStorageSection.swift", "func confirmCacheCleanup("),
         (MAC + "Views/Settings/SettingsSoundSection.swift", "func removalQuestion("),
         (MAC + "Views/Settings/SettingsView.swift", "var decisionOverlay:"),
         (MAC + "Views/Shell/AppShellView+Profiles.swift", "struct ProfileSwitchDialog"),
         (MAC + "Views/Theme/ThemePickerView+OwnWallpapers.swift", "func removalDialog("))


def masked(source, swift):
    """The source with its strings and comments blanked, at the same length: only the code's brackets are left."""
    def blank(match):
        return " " * len(match[0])
    # In Swift an apostrophe opens nothing.
    text = re.sub(r'"(?:\\.|[^"\\\n])*"', blank, source) if swift else STRING.sub(blank, source)
    return COMMENT.sub(blank, text)


def closing(code, start):
    """Where the bracket opened at `start` closes."""
    depth = 0
    for place in range(start, len(code)):
        depth += (code[place] in "([{") - (code[place] in ")]}")
        if depth == 0:
            return place + 1
    return len(code)


def call_around(code, place):
    """The widest call or list around `place`, inside its block; None when there is none."""
    depth, start = 0, None
    for at in range(place - 1, -1, -1):
        if code[at] in ")]}":
            depth += 1
        elif code[at] in "([{":
            if depth:
                depth -= 1
            elif code[at] == "{":
                break
            else:
                start = at
    return None if start is None else (start, closing(code, start))


def dialogs(source, swift=True):
    """What the source passes to each dialog with a destructive button."""
    code = masked(source, swift)
    if swift:
        spans = {call_around(code, mark.start()) for mark in SWIFT_MARK.finditer(code)}
    else:
        spans = {(mark.end() - 1, closing(code, mark.end() - 1)) for mark in PAGE_MARK.finditer(code)}
    return [source[start:end] for start, end in sorted(span for span in spans if span)]


def shown_by_destructive_dialogs(strings, root=ROOT):
    """The catalogue's keys those dialogs name."""
    shown = []
    for folder, pattern in SOURCES:
        for path in sorted((root / folder).rglob(pattern)):
            parts = path.relative_to(root).parts
            if "Tests" in parts or "gen" in parts:
                continue
            shown += dialogs(path.read_text(encoding="utf-8"), swift=path.suffix == ".swift")
    for path, declaration in WORDS:
        source = (root / path).read_text(encoding="utf-8")
        code = masked(source, True)
        start = code.index(declaration)
        shown.append(source[start:closing(code, code.index("{", start))])
    text = "\n".join(shown)

    def named(key):
        written = key.removeprefix("PC: ").replace("\\", "\\\\").replace("\n", "\\n")
        double, single = written.replace('"', '\\"'), written.replace("'", "\\'")
        return f'"{double}"' in text or f"'{single}'" in text
    return {key for key in strings if named(key)}


def texts(item, language):
    """The text in this language, or each of its plural forms; none when it is missing."""
    entry = item.get("localizations", {}).get(language, {})
    forms = entry.get("variations", {}).get("plural", {}).values() if "variations" in entry else [entry]
    return [form["stringUnit"]["value"] for form in forms if "stringUnit" in form]


def listed(strings, shown=frozenset()):
    for key, item in sorted(strings.items()):
        found = {language: texts(item, language) for language in LANGUAGES}
        if key in shown or ENGLISH.search(" ".join([key, *found["en"]])) or FRENCH.search(" ".join(found["fr"])):
            yield key, found


def main():
    def cell(text):
        return text.replace("|", "\\|").replace("\n", "<br>")
    strings = json.loads(CATALOG.read_text(encoding="utf-8"))["strings"]
    rows = list(listed(strings, shown_by_destructive_dialogs(strings)))
    print(f"{len(rows)} texts remove, delete or lose something, or say what stays.\n")
    print("| Key | " + " | ".join(LANGUAGES) + " |\n|" + "---|" * (len(LANGUAGES) + 1))
    for key, found in rows:
        print("| " + " | ".join([cell(key), *(cell(" / ".join(found[language])) or "**missing**" for language in LANGUAGES)]) + " |")


if __name__ == "__main__":
    main()
