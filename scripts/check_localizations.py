#!/usr/bin/env python3
"""Validate translated copy and the localization resources shipped in a built app."""
import argparse
from collections import Counter
import json
from pathlib import Path
import plistlib
import re
from xml.parsers.expat import ExpatError

import names  # architecture/names.json

LANGUAGES = ('en', 'it', 'fr', 'de', 'es', 'pt-BR', 'zh-Hans')
PC_ONLY = "PC: "
PC_LANGUAGES = LANGUAGES  # The languages exported to the PC interface.
REVIEW_STATE = 'needs_review'
# Each language is 'reviewed' by a person or translated by 'ai'; the apps read the same file (TranslationReview.swift).
REVIEW = names.ROOT / 'core/OortLibrary/Resources/TranslationReview.json'
BUNDLE = names.RESOURCE_BUNDLE
PLACEHOLDER = re.compile(r'%(?:(\d+)\$)?(lld|ld|d|@|(?:\.\d+)?f)')
ENGINE_TOKEN = re.compile(r'\{\w+\}')
# SF Symbol names are identifiers: translated, they name no symbol and the icon disappears.
TRANSLATED_SYMBOL = re.compile(r'\b(?:systemImage|systemName|systemSymbolName)\s*:\s*L10n\.')
# French speaks to the player with « tu », in the app as on the site, Windows and phones.
FRENCH_FORMAL = re.compile(r'\b(?:vous|votre|vos|vôtres?|faites|dites|êtes|[^\W\d_]+ez)\b', re.IGNORECASE)
# Words the pattern catches that address nobody. Add one only for such a word.
FRENCH_FORMAL_EXCEPTIONS = {'assez', 'chez'}


def placeholders(text):
    matches = PLACEHOLDER.findall(text.replace('%%', ''))
    return Counter((int(position) if position else index + 1, kind) for index, (position, kind) in enumerate(matches))


def formal_french(text):
    return [word for word in FRENCH_FORMAL.findall(text) if word.lower() not in FRENCH_FORMAL_EXCEPTIONS]


def reviewed_languages(path=REVIEW):
    states = json.loads(path.read_text(encoding='utf-8'))
    return tuple(language for language in LANGUAGES if states.get(language) == 'reviewed')


def check_review(path=REVIEW):
    states = json.loads(path.read_text(encoding='utf-8'))
    return ([f'{language}: unknown review state {states.get(language)!r}' for language in LANGUAGES if states.get(language) not in ('reviewed', 'ai')]
            + [f'{language}: not a language of the app, in the review file' for language in sorted(states.keys() - set(LANGUAGES))])


def check_catalog(path, review_counts=None):
    errors = []
    # A PC text may ship as a draft, counted, until a fluent speaker read it. Never in a reviewed language.
    reviewed = reviewed_languages()
    try:
        catalog = json.loads(path.read_text())
    except (OSError, ValueError) as error:
        return [f'Cannot read catalog: {error}']
    if catalog.get('sourceLanguage') != 'en':
        errors.append('Catalog source language must be en')
    for key, item in catalog.get('strings', {}).items():
        localizations = item.get('localizations', {})
        pc_only = key.startswith(PC_ONLY)
        source_plural = localizations.get('en', {}).get('variations', {}).get('plural')
        for language in sorted(localizations.keys() - set(LANGUAGES)):
            errors.append(f'{language}: not a language of the app, for {key!r}')
        for language in LANGUAGES:
            entry = localizations.get(language)
            if entry is None:
                errors.append(f'{language}: missing translation for {key!r}')
                continue
            variants = entry.get('variations', {}).get('plural')
            if variants is None:
                units = [entry.get('stringUnit', {})]
                if pc_only and source_plural is not None:
                    errors.append(f'{language}: missing plural forms for {key!r}')
            else:
                units = [variant.get('stringUnit', {}) for variant in variants.values()]
                if 'stringUnit' in entry:
                    errors.append(f'{language}: both a string and plural forms for {key!r}')
                if not {'one', 'other'}.issubset(variants):
                    errors.append(f'{language}: incomplete plurals for {key!r}')
            states = ('translated', REVIEW_STATE) if pc_only and language not in reviewed else ('translated',)
            for unit in units:
                value = unit.get('value', '')
                if not value.strip() or unit.get('state') not in states:
                    errors.append(f'{language}: unfinished translation for {key!r}')
                if placeholders(value) != placeholders(key):
                    errors.append(f'{language}: placeholder mismatch for {key!r}')
                if sorted(ENGINE_TOKEN.findall(value)) != sorted(ENGINE_TOKEN.findall(key)):
                    errors.append(f'{language}: engine token mismatch for {key!r}')
                if language == 'fr' and formal_french(value):
                    errors.append(f'fr: use « tu », not {", ".join(formal_french(value))}, for {key!r}')
            if review_counts is not None and any(unit.get('state') == REVIEW_STATE for unit in units):
                review_counts[language] += 1
    return errors


def check_achievements(root):
    errors = []
    for path in sorted(root.rglob('achievements-*.json')):
        for item in json.loads(path.read_text(encoding='utf-8'))['achievements']:
            for field in ('title', 'description'):
                words = formal_french(item[field]['fr'])
                if words:
                    errors.append(f'{path.name}: fr: use « tu », not {", ".join(words)}, for {item["id"]} {field}')
    return errors


def check_sources(root):
    errors = []
    for path in sorted(root.rglob('*.swift')):
        for number, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
            if TRANSLATED_SYMBOL.search(line):
                errors.append(f'{path.relative_to(root)}:{number}: symbol name passed through L10n')
    return errors


def check_app(app, catalog):
    """The app declares every language and carries the catalogue it was built with, as written: L10n reads it."""
    errors = []
    try:
        info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    except (OSError, ValueError, plistlib.InvalidFileException, ExpatError, UnicodeError):
        return ['App Info.plist missing or invalid']
    if not set(LANGUAGES).issubset(info.get('CFBundleLocalizations', [])):
        errors.append('App Info.plist does not declare every interface language')
    shipped = app / 'Contents/Resources' / BUNDLE / 'Contents/Resources/Localizable.xcstrings'
    if not shipped.is_file():
        return errors + ['String catalogue missing from the app bundle']
    if shipped.read_bytes() != catalog.read_bytes():
        errors.append('The app bundle carries another string catalogue than its source')
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--catalog', type=Path, default=Path(__file__).resolve().parents[1] / 'core/OortLibrary/Resources/Localizable.xcstrings')
    parser.add_argument('--app', type=Path)
    parser.add_argument('--sources', type=Path, action='append',
                        help='a folder of Swift sources; default: every module of architecture/names.json')
    args = parser.parse_args()
    sources = args.sources or [names.ROOT / module['path'] for module in names.MODULES.values()]
    review_counts = Counter()
    errors = check_review() + check_catalog(args.catalog, review_counts)
    for folder in sources:
        errors += check_sources(folder) + check_achievements(folder)
    if args.app:
        errors += check_app(args.app, args.catalog)
    if errors:
        for error in errors:
            print(error)
        return 1
    if review_counts:
        waiting = ', '.join(f'{language} {count}' for language, count in sorted(review_counts.items()))
        print(f'PC strings awaiting a fluent speaker: {waiting}')
    print(f'Localization checks passed ({len(LANGUAGES)} languages, placeholders, plurals, symbol names and French « tu »).')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
