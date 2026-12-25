#!/usr/bin/env python3
"""Check the real integration wiring without mounting Settings or using local accounts."""

from itertools import product
import json
from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[4]
VIEWS = ROOT / "apps/mac/OortMac/Views"


class IntegrationContract(unittest.TestCase):
    def test_switch_arrival_does_not_prepare_or_import_keys(self):
        settings = (VIEWS / "Settings/SettingsView.swift").read_text()
        engine = (VIEWS / "Settings/SettingsEngineSection.swift").read_text()
        self.assertRegex(settings, r"openedFromIntegrations = State\(initialValue: router.previousRoute == \.integrations\)")
        self.assertRegex(settings, r"\.environment\(\\\.passiveSettingsArrival, openedFromIntegrations && section == initialSection\)")
        self.assertRegex(engine, r"\.onAppear \{\s*if !passiveArrival \{ setup.prepareBuildEnvironmentIfNeeded\(\) \}\s*publishActions\(\)")
        self.assertRegex(engine, r"if passiveArrival \{ setup.refreshCompatibility\(\) \}\s*else \{ setup.detectEnvironment\(\) \}")
        self.assertEqual(engine.count("setup.detectEnvironment()"), 1, "Both click and controller use the same re-check")

    def test_nextendo_arrival_does_not_send_or_rotate_tokens(self):
        api = (VIEWS / "Settings/SettingsAPISection.swift").read_text()
        self.assertIn("!passiveArrival || nextendoRequested", api)
        self.assertRegex(api, r"if canContactNextendo && supportsNextendo && accountOnly \{ nextendo.check")
        self.assertRegex(api, r"\.onChange\(of: supportsNextendo\).*?\n\s*if canContactNextendo, accountOnly")
        self.assertRegex(api, r"\.task\(id: canContactNextendo \? friendsRefreshClient : nil\) \{\s*guard canContactNextendo")
        self.assertRegex(api, r"\.task\(id: passiveArrival \? nil : key\) \{\s*guard !passiveArrival, image == nil")
        self.assertIn('.init("Check status", action: checkNextendo)', api)
        self.assertRegex(api, r"func checkNextendo\(\) \{\s*nextendoRequested = true\s*nextendo.check\(clientID: clientID\)")

    def test_drive_arrival_does_not_run_rclone_or_replay_pending_recovery(self):
        settings = (VIEWS / "Settings/SettingsView.swift").read_text()
        cloud = (VIEWS / "Settings/SettingsCloudLibrarySection.swift").read_text()
        self.assertIn("$recovery.dropFirst(openedFromIntegrations ? 1 : 0)", settings)
        self.assertRegex(cloud, r"\.task\(id: Inspection\(enabled: !passiveArrival \|\| advanced,")
        self.assertRegex(cloud, r"guard !passiveArrival \|\| advanced else \{ inspecting = false; return \}")

    def test_settings_consumes_confirmation_repeated_from_integrations(self):
        settings = (VIEWS / "Settings/SettingsView.swift").read_text()
        self.assertRegex(settings, r"case 36, 49, 76:\s*if typing \{ return event \}\s*"
                                  r"guard !event.isARepeat else \{ return nil \}\s*action = \.confirm")

    def test_choose_the_information_ignores_the_confirmation_held_from_options(self):
        view = (VIEWS / "GameOptions/ChangeMetadataView.swift").read_text()
        self.assertRegex(view, r"case 36, 76, 49: if !event.isARepeat \{ chooseFocused\(\) \}\n")

    def test_spotlight_leaves_header_focus_when_wheel_enters_content(self):
        input_view = (VIEWS / "Spotlight/SpotlightView+Input.swift").read_text()
        selection = (VIEWS / "Spotlight/SpotlightView+Selection.swift").read_text()
        header = (VIEWS / "Shell/IntegrationBar+Input.swift").read_text()
        self.assertRegex(input_view, r"func scrollPage[\s\S]*?mutate \{ \$0.focus = \.pills; \$0.pillIndex = 0 \}")
        self.assertRegex(selection, r"if viewModel.spotlight.focus == \.row, state.focus != \.row \{\s*"
                                    r"router.integrationBarFocused = false\s*profileFocused = false")
        self.assertRegex(header, r"if integrationBarFocused, \[\.secondaryAction, \.contextAction, \.jumpToStart, \.jumpToEnd\]"
                                 r"\.contains\(action\) \{ return true \}")

    def test_navigating_up_can_scroll_back_to_the_first_integration(self):
        # Every screen of the core is drawn by ScreenView: the stored focus scrolls, the screen's initial focus guards it.
        page = (VIEWS / "OortUI/ScreenView.swift").read_text()
        self.assertRegex(page, r"scrollFocus: focus, initialFocus: screen\.initialFocus")
        shared = (VIEWS / "OortUI/OortPage.swift").read_text()
        self.assertRegex(shared, r"guard let id, old != id \|\| id != initialFocus \|\| restoreScroll")

    def test_access_copy_names_actual_destinations_plainly_in_every_language(self):
        # The core decides every entry once, for every system (IntegrationFacts.decided).
        source = (ROOT / "core/OortLibrary/Settings/IntegrationFacts.swift").read_text()
        catalog = json.loads((ROOT / "core/OortLibrary/Resources/Localizable.xcstrings").read_text())["strings"]
        sections = re.split(r"^        case \.(\w+):$", source.split("private func decided(", 1)[1], flags=re.MULTILINE)
        self.assertEqual(set(sections[1::2]), {"switchGames", "steam", "macApps", "programs", "online", "drive", "nextendo",
                                               "images", "saves"})
        for row, body in zip(sections[1::2], sections[2::2]):
            fields = re.findall(r'(reads|writes|sends): (?:listsInstalls \? )?"([^"]+)"(?: : "([^"]+)")?', body)
            rights = {right: (pc, mac or pc) for right, pc, mac in fields}
            self.assertEqual(set(rights), {"reads", "writes", "sends"}, row)
            self.assertEqual({right for right, _, mac in fields if mac}, {"reads", "sends"} if row == "steam" else set())
            for language, mac in product(["en", "it", "fr", "de", "es", "pt-BR", "zh-Hans"],
                                         (False, True) if row == "steam" else (False,)):
                with self.subTest(row=row, language=language, mac=mac):
                    rendered = {right: catalog[keys[mac]]["localizations"][language]["stringUnit"]["value"]
                                for right, keys in rights.items()}
                    self.assertTrue(all(value.strip() for value in rendered.values()))
                    # The player's words: no format, protocol or tool name stands for what it means.
                    for value in rendered.values():
                        for jargon in ["App ID", "CDN", "API", "OAuth", "rclone", "manifests?", "manifestes?", "tokens?", "jetons?",
                                       "cache", "commit"]:
                            self.assertNotRegex(value, re.compile(rf"(?<![\w-]){jargon}(?![\w-])", re.IGNORECASE))
                    for term in {"switchGames": ["GitHub", "Apple"], "steam": ["Steam"], "macApps": [], "programs": [],
                                 "online": ["Steam"],
                                 "drive": ["Google"], "nextendo": ["Nextendo"],
                                 "images": ["SteamGridDB", "IGDB", "Twitch", "Nlib", "Nintendo", "LaunchBox", "GameTDB", "Switch Icon Showdown"],
                                 "saves": ["iCloud", "Apple"]}[row]:
                        self.assertIn(term, rendered["sends"])
                    if row == "images" and language in ("en", "fr"):
                        self.assertIn("Wikidata", rendered["sends"])
                    if row == "switchGames" and language in ("en", "fr"):
                        self.assertIn("private copy" if language == "en" else "copie privée", rendered["writes"])
                    if row == "saves" and language in ("en", "fr"):
                        self.assertIn("choice" if language == "en" else "choix", rendered["writes"])


if __name__ == "__main__":
    unittest.main()
