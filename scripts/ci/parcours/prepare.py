"""Prepare a scratch checkout; the product sources in Git are not modified."""

import shutil
from pathlib import Path


def prepare(tree: Path, fixture: Path) -> None:
    app = tree / "apps/mac/OortMac"
    shutil.copyfile(fixture, app / "ParcoursFixture.swift")
    profile = tree / "core/OortLibrary/App/AppDataProfile.swift"
    source = profile.read_text()
    before = "    static let oortProbeHome ="
    if source.count(before) != 1:
        raise RuntimeError("The Debug fixture-home hook changed")
    profile.write_text(source.replace(before, "    package static let oortProbeHome ="))
    changes = {
        "NXLibraryApp.swift": [
            ("@main\nstruct NXLibraryApp", "struct NXLibraryApp"),
        ],
        "Views/Shell/AppShellView.swift": [
            (
                "init(state: AppShellState) {",
                "init(state: AppShellState, trialUpdater: AppUpdater? = nil) {\n"
                "        _updater = StateObject(wrappedValue: trialUpdater ?? AppUpdater())",
            ),
        ],
        "Views/Shell/AppShellState.swift": [
            (
                "repository: CatalogRepository) {",
                "repository: CatalogRepository, registerNotifications: Bool = true) {",
            ),
            (
                "localProfiles: profiles)",
                "localProfiles: profiles, registerNotifications: registerNotifications)",
            ),
        ],
        "Views/Settings/SettingsView.swift": [
            (
                ".onChange(of: focusArea == .rows ? focusedRow?.rowID : nil) { _, rowID in",
                ".onChange(of: focusArea == .rows ? focusedRow?.rowID : nil, initial: true) { _, rowID in\n"
                "                ParcoursFixture.settingsFocus = rowID\n"
                "            }\n"
                "            .onChange(of: focusArea == .rows ? focusedRow?.rowID : nil) { _, rowID in",
            ),
        ],
        "Views/GameOptions/GameOptionsView+Confirmation.swift": [
            (
                "cancelIndex: 0, destructive: [1], onCancel: dismissConfirm) { index in\n"
                "                    if index == 1 { runConfirm() } else { dismissConfirm() }\n"
                "                }",
                "cancelIndex: 0, destructive: [1], onCancel: dismissConfirm) { index in\n"
                "                    if index == 1 { runConfirm() } else { dismissConfirm() }\n"
                "                }\n"
                "                .onChange(of: confirmFocus == .confirm, initial: true) { _, confirm in\n"
                "                    ParcoursFixture.removalFocus = confirm ? \"remove\" : \"cancel\"\n"
                "                }\n"
                "                .onDisappear { ParcoursFixture.removalFocus = nil }",
            ),
        ],
        "Views/GameOptions/GameOptionsView.swift": [
            (
                ".onDisappear(perform: removeKeyMonitor)",
                ".onChange(of: focusedRow == .removeGame, initial: true) { _, focused in\n"
                "            ParcoursFixture.removeRowFocused = focused\n"
                "        }\n"
                "        .onDisappear { ParcoursFixture.removeRowFocused = false }\n"
                "        .onDisappear(perform: removeKeyMonitor)",
            ),
        ],
    }
    for relative, replacements in changes.items():
        path = app / relative
        source = path.read_text()
        for before, after in replacements:
            if source.count(before) != 1:
                raise RuntimeError(f"Fixture anchor changed in {relative}: {before}")
            source = source.replace(before, after)
        path.write_text(source)
