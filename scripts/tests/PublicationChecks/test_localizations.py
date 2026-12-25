import importlib.util
import json
import plistlib
from collections import Counter
from pathlib import Path
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[3] / 'scripts/check_localizations.py'


class LocalizationChecks(unittest.TestCase):
    def module(self):
        spec = importlib.util.spec_from_file_location('check_localizations', SCRIPT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def test_missing_translation_and_changed_placeholder_are_rejected(self):
        module = self.module()
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'Localizable.xcstrings'
            translations = {language: {'stringUnit': {'state': 'translated', 'value': 'Game %@'}}
                            for language in module.LANGUAGES}
            path.write_text(json.dumps({'sourceLanguage': 'en', 'strings': {'Game %@': {'localizations': translations}}, 'version': '1.0'}))
            self.assertEqual(module.check_catalog(path), [])
            del translations['de']
            translations['it']['stringUnit']['value'] = 'Gioco %lld'
            path.write_text(json.dumps({'sourceLanguage': 'en', 'strings': {'Game %@': {'localizations': translations}}, 'version': '1.0'}))
            errors = module.check_catalog(path)
            self.assertTrue(any('de' in error for error in errors))
            self.assertTrue(any('placeholder' in error.lower() for error in errors))

    def test_the_review_file_decides_where_a_draft_may_ship(self):
        module = self.module()
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'TranslationReview.json'
            states = {language: 'reviewed' if language in ('en', 'fr', 'de') else 'ai' for language in module.LANGUAGES}
            path.write_text(json.dumps(states))
            self.assertEqual(module.reviewed_languages(path), ('en', 'fr', 'de'))
            self.assertEqual(module.check_review(path), [])
            path.write_text(json.dumps({**states, 'it': 'checked', 'ja': 'ai'}))
            self.assertEqual(module.check_review(path), ["it: unknown review state 'checked'", 'ja: not a language of the app, in the review file'])
        self.assertLessEqual({'en', 'fr'}, set(module.reviewed_languages()))

    def test_italian_cloud_import_counts_other_games(self):
        catalog = SCRIPT.parents[1] / 'core/OortLibrary/Resources/Localizable.xcstrings'
        strings = json.loads(catalog.read_text(encoding='utf-8'))['strings']
        italian = strings['and %lld more']['localizations']['it']['variations']['plural']
        for category, count, expected in (
            ('one', 1, 'e %lld altro gioco'),
            ('other', 2, 'e altri %lld giochi'),
        ):
            with self.subTest(count=count):
                self.assertEqual(italian[category]['stringUnit']['value'], expected)

    def test_chinese_achievement_tier_announces_unlocked_count(self):
        catalog = SCRIPT.parents[1] / 'core/OortLibrary/Resources/Localizable.xcstrings'
        strings = json.loads(catalog.read_text(encoding='utf-8'))['strings']
        label = strings['%1$@, %2$d of %3$d']['localizations']['zh-Hans']['stringUnit']['value']
        rendered = label.replace('%1$@', '金级').replace('%2$d', '3').replace('%3$d', '12')
        self.assertEqual(rendered, '金级，已解锁 3 个，共 12 个')

    def test_engine_tokens_stay_as_they_are_in_every_language(self):
        module = self.module()
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'Localizable.xcstrings'
            translations = {language: {'stringUnit': {'state': 'translated', 'value': 'Players: {joined} of {min}'}}
                            for language in module.LANGUAGES}
            catalog = {'sourceLanguage': 'en', 'strings': {'Players: {joined} of {min}': {'localizations': translations}}}
            path.write_text(json.dumps(catalog))
            self.assertEqual(module.check_catalog(path), [])
            for language in module.LANGUAGES:
                for broken in ('Joueurs : {joined} sur', 'Joueurs : {joint} sur {min}',
                               'Joueurs : {joined} sur {min} {max}'):
                    translations[language]['stringUnit']['value'] = broken
                    path.write_text(json.dumps(catalog))
                    self.assertTrue(any(f'{language}: engine token mismatch' in error
                                        for error in module.check_catalog(path)))
                translations[language]['stringUnit']['value'] = 'Players: {joined} of {min}'

    def test_symbol_names_never_go_through_translation(self):
        module = self.module()
        with tempfile.TemporaryDirectory() as root:
            source = Path(root) / 'View.swift'
            source.write_text('Label(L10n.text("Live output"), systemImage: "terminal")\n')
            self.assertEqual(module.check_sources(Path(root)), [])
            source.write_text('Label(L10n.text("Live output"), systemImage: L10n.text("terminal"))\n')
            errors = module.check_sources(Path(root))
            self.assertEqual(len(errors), 1)
            self.assertIn('View.swift:1', errors[0])

    def test_pc_only_entries_require_all_languages_and_preserve_placeholders(self):
        module = self.module()
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'Localizable.xcstrings'
            translations = {language: {'stringUnit': {'state': 'translated', 'value': 'Game %@'}}
                            for language in module.LANGUAGES}
            catalogue = {'sourceLanguage': 'en', 'strings': {'PC: Game %@': {'localizations': translations}}}
            translations['de']['stringUnit']['state'] = 'needs_review'
            path.write_text(json.dumps(catalogue))
            counts = Counter()
            self.assertEqual(module.check_catalog(path, counts), [])
            self.assertEqual(counts, {'de': 1})
            translations['en']['stringUnit']['value'] = 'Game %lld'
            translations['de']['stringUnit']['value'] = 'Spiel %lld'
            translations['it']['stringUnit']['state'] = 'new'
            translations['pt-BR']['stringUnit']['value'] = ' '
            translations['ja'] = translations['zh-Hans']
            del translations['fr']
            del translations['es']
            path.write_text(json.dumps(catalogue))
            errors = module.check_catalog(path)
            self.assertEqual(len(errors), 8)
            for expected in ('en: placeholder mismatch', 'fr: missing translation', 'es: missing translation',
                             'de: placeholder mismatch', 'it: unfinished', 'pt-BR: unfinished',
                             'pt-BR: placeholder mismatch', 'ja: not a language'):
                self.assertTrue(any(error.startswith(expected) for error in errors), expected)

    def test_only_pc_drafts_outside_english_and_french_can_wait_for_review(self):
        module = self.module()
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'Localizable.xcstrings'

            def plural(state):
                return {'variations': {'plural': {
                    'one': {'stringUnit': {'state': state, 'value': '%lld game'}},
                    'other': {'stringUnit': {'state': state, 'value': '%lld games'}}}}}

            translations = {language: plural('translated') for language in module.LANGUAGES}
            translations['de'] = plural('needs_review')

            def write(key):
                path.write_text(json.dumps({'sourceLanguage': 'en', 'strings': {key: {'localizations': translations}}}))

            write('PC: %lld games')
            counts = Counter()
            self.assertEqual(module.check_catalog(path, counts), [])
            self.assertEqual(counts, {'de': 1})
            write('%lld games')
            self.assertTrue(any(error.startswith('de: unfinished') for error in module.check_catalog(path)))
            translations['fr'] = plural('needs_review')
            del translations['de']['variations']['plural']['one']
            translations['es']['stringUnit'] = {'state': 'translated', 'value': '%lld games'}
            translations['it'] = {'stringUnit': {'state': 'translated', 'value': '%lld games'}}
            write('PC: %lld games')
            errors = module.check_catalog(path)
            for expected in ('fr: unfinished', 'de: incomplete plurals', 'es: both a string and plural',
                             'it: missing plural forms'):
                self.assertTrue(any(error.startswith(expected) for error in errors), expected)

    def test_shipped_pc_drafts_are_counted_but_never_missing_or_changed(self):
        module = self.module()
        self.assertEqual(set(module.PC_LANGUAGES), set(module.LANGUAGES))
        drafts = ('de', 'es', 'it', 'pt-BR', 'zh-Hans')
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'Localizable.xcstrings'

            def errors(change, key='PC: Copy %@ into %@', counts=None):
                translations = {language: {'stringUnit': {'state': 'needs_review' if language in drafts else 'translated',
                                                          'value': 'Copy %@ into %@'}} for language in module.LANGUAGES}
                change(translations)
                path.write_text(json.dumps({'sourceLanguage': 'en', 'strings': {key: {'localizations': translations}}}))
                return module.check_catalog(path, counts)

            counts = Counter()
            self.assertEqual(errors(lambda _: None, counts=counts), [])
            self.assertEqual(counts, {language: 1 for language in drafts})
            for language in drafts:
                with self.subTest(language=language):
                    self.assertEqual(errors(lambda all: all.pop(language)),
                                     [f"{language}: missing translation for 'PC: Copy %@ into %@'"])
                    self.assertEqual(errors(lambda all: all[language]['stringUnit'].update(value='Copy %@')),
                                     [f"{language}: placeholder mismatch for 'PC: Copy %@ into %@'"])
            for language in ('en', 'fr'):
                with self.subTest(language=language):
                    self.assertEqual(errors(lambda all: all[language]['stringUnit'].update(state='needs_review')),
                                     [f"{language}: unfinished translation for 'PC: Copy %@ into %@'"])
            self.assertEqual(len(errors(lambda _: None, key='Copy %@ into %@')), len(drafts), 'a shared key is never a draft')

    def test_pc_projection_exports_the_seven_languages(self):
        import generate_pc

        projected = generate_pc.translations(['%lld games in your library'])
        self.assertEqual(set(projected), set(self.module().LANGUAGES))
        for language, texts in projected.items():
            self.assertEqual(set(texts), set(projected['en']), language)
        self.assertEqual(projected['en']['%lld games in your library']['one'], '%lld game in your library')
        self.assertEqual(projected['fr']['%lld games in your library']['other'], '%lld jeux dans ta bibliothèque')

    def test_french_formal_address_is_rejected(self):
        module = self.module()
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'Localizable.xcstrings'
            translations = {language: {'stringUnit': {'state': 'translated', 'value': 'Game'}}
                            for language in module.LANGUAGES}
            catalog = {'sourceLanguage': 'en', 'strings': {'Game': {'localizations': translations}}, 'version': '1.0'}
            translations['fr']['stringUnit']['value'] = 'Il y a assez de jeux chez toi.'
            path.write_text(json.dumps(catalog))
            self.assertEqual(module.check_catalog(path), [])
            for formal in ('Vous jouez.', 'Votre jeu', 'Vos jeux', 'Le vôtre', 'Choisissez un jeu', 'Faites glisser', 'Réessayez.'):
                translations['fr']['stringUnit']['value'] = formal
                path.write_text(json.dumps(catalog))
                errors = module.check_catalog(path)
                self.assertTrue(errors and 'tu' in errors[0], formal)
            translations['fr'] = {'variations': {'plural': {
                'one': {'stringUnit': {'state': 'translated', 'value': 'Un jeu'}},
                'other': {'stringUnit': {'state': 'translated', 'value': 'Vos jeux'}}}}}
            path.write_text(json.dumps(catalog))
            self.assertEqual(len(module.check_catalog(path)), 1)
            pack = Path(root) / 'achievements-test.json'
            pack.write_text(json.dumps({'achievements': [{'id': 'a', 'title': {'fr': 'Coquillage'},
                                                          'description': {'fr': 'Trouvez un coquillage.'}}]}))
            self.assertEqual(len(module.check_achievements(Path(root))), 1)

    def test_empty_or_incomplete_bundle_is_rejected(self):
        module = self.module()
        with tempfile.TemporaryDirectory() as root:
            catalog = Path(root) / 'Localizable.xcstrings'
            catalog.write_text('{"sourceLanguage": "en", "strings": {}}')
            errors = module.check_app(Path(root) / 'Missing.app', catalog)
            self.assertTrue(errors)
            self.assertTrue(any('bundle' in error.lower() or 'plist' in error.lower() for error in errors))

    def test_the_app_carries_its_source_catalogue_as_written(self):
        module = self.module()
        with tempfile.TemporaryDirectory() as root:
            catalog = Path(root) / 'Localizable.xcstrings'
            catalog.write_text('{"sourceLanguage": "en", "strings": {}}')
            app = Path(root) / 'Game.app'
            info = app / 'Contents/Info.plist'
            info.parent.mkdir(parents=True)
            info.write_bytes(plistlib.dumps({'CFBundleLocalizations': list(module.LANGUAGES)}))
            shipped = app / 'Contents/Resources' / module.BUNDLE / 'Contents/Resources/Localizable.xcstrings'
            self.assertEqual(module.check_app(app, catalog), ['String catalogue missing from the app bundle'])
            shipped.parent.mkdir(parents=True)
            shipped.write_text('{"sourceLanguage": "en", "strings": {"Old": {}}}')
            self.assertEqual(module.check_app(app, catalog),
                             ['The app bundle carries another string catalogue than its source'])
            shipped.write_bytes(catalog.read_bytes())
            self.assertEqual(module.check_app(app, catalog), [])
