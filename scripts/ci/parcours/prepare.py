"""Prepare a scratch checkout; the product sources in Git are not modified."""

import shutil
from pathlib import Path


def prepare(tree: Path, fixture: Path) -> None:
    app = tree / "apps/mac/OortMac"
    shutil.copyfile(fixture, app / "ParcoursFixture.swift")
    shutil.copyfile(fixture.with_name("Controllers.swift"), app / "ParcoursControllers.swift")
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
            (
                ".onChange(of: overlayOwnsInput, initial: true) { _, active in",
                ".onChange(of: controllerProbeFocus, initial: true) { _, focus in\n"
                "            ParcoursFixture.controllerFocus = focus\n"
                "        }\n"
                "        .onChange(of: overlayOwnsInput, initial: true) { _, active in",
            ),
            (
                "    private func reportOverlayInput(_ active: Bool) {",
                "    private var controllerProbeFocus: String {\n"
                "        guard focusArea == .rows, let row = focusedRow else { return \"\" }\n"
                "        return row.buttonIDs.indices.contains(rowButton) ? row.buttonIDs[rowButton] : row.id\n"
                "    }\n\n    private func reportOverlayInput(_ active: Bool) {",
            ),
        ],
        "Views/Players/PlayersScreen.swift": [
            (
                ".onDisappear { model.endCapture() }",
                ".onChange(of: model.focus, initial: true) { _, focus in\n"
                "            ParcoursFixture.playersFocus = String(describing: focus)\n"
                "        }\n"
                "        .onDisappear { ParcoursFixture.playersFocus = \"\"; model.endCapture() }",
            ),
        ],
        "Services/GameControllerService.swift": [
            (
                "self.init(gcSource: EmptyControllerSource(), hidSource: EmptyControllerSource())",
                "self.init(gcSource: ParcoursControllers.shared.gc, hidSource: ParcoursControllers.shared.hid)",
            ),
        ],
        "ViewModels/AppViewModel+Players.swift": [
            (
                "let ancestry = Self.playerEngineProof(for: path)",
                "let ancestry = ParcoursFixture.pads.previewAncestry ?? Self.playerEngineProof(for: path)",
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
