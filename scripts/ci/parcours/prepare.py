"""Prepare a scratch checkout; the product sources in Git are not modified."""

import shutil
from pathlib import Path


def prepare(tree: Path, fixture: Path, *, manettes: bool = False, keyboard_diagnostic: bool = False) -> None:
    app = tree / "apps/mac/OortMac"
    shutil.copyfile(fixture, app / "ParcoursFixture.swift")
    if manettes:
        shutil.copyfile(fixture.with_name("Controllers.swift"), app / "ParcoursControllers.swift")
        shutil.copyfile(fixture.with_name("KeyboardTrace.swift"), app / "ParcoursKeyboardTrace.swift")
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
    if not manettes:
        for path in ("Views/Players/PlayersScreen.swift", "ViewModels/AppViewModel+Players.swift"):
            del changes[path]
        changes["Views/Settings/SettingsView.swift"] = changes["Views/Settings/SettingsView.swift"][:1]
    if manettes:
        # The runner sets one variant only in a fresh diagnostic profile, after the strict suite.
        variant = 'ProcessInfo.processInfo.environment["OORT_AX_DIAGNOSTIC"]'
        changes["Views/Components/SeleneOverlay.swift"] = [
            (
                "        .accessibilityAddTraits(.isModal)",
                f'        .accessibilityAddTraits(style == .search && {variant} == "no-search-modal" ? [] : .isModal)',
            ),
        ]
        changes["Views/Settings/SettingsView.swift"] += [
            (
                "        .seleneOverlayOwnership(router.settingsDecision == nil)\n        .overlay { decisionOverlay }",
                "        .modifier(ParcoursDecisionBoundary(ownsInput: router.settingsDecision == nil,\n"
                f'                                          separate: {variant} == "decision-sibling",\n'
                "                                          decision: decisionOverlay))",
            ),
            (
                "struct SettingsView: View {",
                "private struct ParcoursDecisionBoundary<Decision: View>: ViewModifier {\n"
                "    let ownsInput: Bool\n"
                "    let separate: Bool\n"
                "    let decision: Decision\n\n"
                "    @ViewBuilder func body(content: Content) -> some View {\n"
                "        if separate {\n"
                "            ZStack {\n"
                "                content.seleneOverlayOwnership(ownsInput)\n"
                "                decision\n"
                "            }\n"
                "        } else {\n"
                "            content.seleneOverlayOwnership(ownsInput).overlay { decision }\n"
                "        }\n"
                "    }\n"
                "}\n\n"
                "struct SettingsView: View {",
            ),
        ]
        changes["ParcoursFixture.swift"] = [
            (
                "    static var removeRowFocused = false\n",
                "    static var removeRowFocused = false\n"
                "    static var controllerFocus = \"\"\n"
                "    static var playersFocus = \"\"\n"
                "    static let pads = ParcoursControllers.shared\n",
            ),
            (
                "        session = fixture\n",
                "        session = fixture\n"
                '        if env["OORT_KEYBOARD_DIAGNOSTIC"] == "1" { traceInput() }\n',
            ),
            (
                "            AppShellView(state: fixture.shell, trialUpdater: fixture.updater)\n",
                "            AppShellView(state: fixture.shell, trialUpdater: fixture.updater)\n"
                "                .environment(\\.openURL, OpenURLAction { OutsideOort.open($0) ? .handled : .discarded })\n",
            ),
            (
                "                        try arrange(String(fields[1]))",
                "                        try await arrange(String(fields[1]))",
            ),
            (
                "    private func arrange(_ command: String) throws {\n",
                "    private func arrange(_ command: String) async throws {\n"
                '        if command != "read", ProcessInfo.processInfo.environment["OORT_KEYBOARD_DIAGNOSTIC"] == "1" {\n'
                '            ParcoursFixture.trace("fixture \\(command)")\n'
                "        }\n",
            ),
            (
                '        case "left", "right", "up", "down", "confirm", "cancel", "secondary":',
                '        case "left", "right", "up", "down", "confirm", "cancel", "secondary", "save":',
            ),
            (
                '                "confirm": .confirm, "cancel": .cancel, "secondary": .secondaryAction,\n',
                '                "confirm": .confirm, "cancel": .cancel, "secondary": .secondaryAction, "save": .contextAction,\n',
            ),
            (
                '            route(action)\n        case "e17":',
                '            route(action)\n        case let name where name.hasPrefix("pads-"):\n'
                "            try await ParcoursFixture.pads.arrange(name, shell: shell, game: games[2], home: home)\n"
                '        case "e17":',
            ),
            (
                '            "scrollEnd": String(updater.notesScrollEnd),\n        ]',
                '            "scrollEnd": String(updater.notesScrollEnd),\n'
                "        ].merging(ParcoursFixture.pads.snapshot(settings: shell.settings, router: router)) { _, pad in pad }",
            ),
        ]
        changes["Services/GameControllerService.swift"] = [
            (
                "self.init(gcSource: EmptyControllerSource(), hidSource: EmptyControllerSource())",
                "self.init(gcSource: ParcoursControllers.shared.gc, hidSource: ParcoursControllers.shared.hid,\n"
                "                      preferences: AppData.preferences)",
            ),
        ]
    if keyboard_diagnostic:
        changes["Views/OortUI/OortKeyboard.swift"] = [
            ("            self.controllerInHand = controller",
             '            ParcoursFixture.trace("hand publisher controller=\\(controller)")\n'
             "            self.controllerInHand = controller"),
            ("        self.window = window",
             '        ParcoursFixture.trace("follow \\(Self.probeWindow(window))")\n'
             "        self.window = window"),
            ("            // Focus settles after the responder changes hands:",
             '            ParcoursFixture.trace("KVO firstResponder windowObject=\\(ObjectIdentifier(window))")\n'
             "            // Focus settles after the responder changes hands:"),
            ("        guard self.window === window else { return }",
             '        ParcoursFixture.trace("read responder \\(Self.probeWindow(window)) '
             'controller=\\(controllerInHand) ownKeys=\\(ownKeys) open=\\(isOpen)")\n'
             "        guard self.window === window else { return }"),
            ("        isOpen = true",
             '        ParcoursFixture.trace("open \\(Self.probeWindow(window))")\n'
             "        isOpen = true"),
            ("    private func close() {",
             '    private func close(caller: String = #function) {\n'
             '        ParcoursFixture.trace("close caller=\\(caller) wasOpen=\\(isOpen) \\(Self.probeWindow(window))")'),
            ("    static func isSecret(_ owner:",
             "    private static func probeWindow(_ window: NSWindow?) -> String {\n"
             '        guard let window else { return "window=nil" }\n'
             "        let responder = window.firstResponder\n"
             '        let id = responder.map { String(describing: ObjectIdentifier($0)) } ?? "nil"\n'
             '        return "window=\\(window.windowNumber) key=\\(window.isKeyWindow) active=\\(NSApp.isActive) "\n'
             '            + "responder=\\(String(describing: responder.map { type(of: $0) })) \\(id) "\n'
             '            + "editable=\\((responder as? NSTextView)?.isEditable == true)"\n'
             "    }\n\n    static func isSecret(_ owner:"),
            ("    func handle(_ action: GamepadAction) -> Bool {",
             "    func handle(_ action: GamepadAction) -> Bool {\n"
             '        ParcoursFixture.trace("keyboard receives \\(action) open=\\(isOpen)")'),
        ]
        changes["Views/Search/FindGameView.swift"] = [
            ("            fieldFocused = true\n            installKeyMonitor()",
             '            ParcoursFixture.trace("search modal appeared; request field focus")\n'
             "            fieldFocused = true\n            installKeyMonitor()"),
            ("        .onDisappear(perform: removeKeyMonitor)",
             '        .onChange(of: fieldFocused) { _, value in ParcoursFixture.trace("search focus=\\(value)") }\n'
             '        .onDisappear { ParcoursFixture.trace("search modal disappeared"); removeKeyMonitor() }'),
            ("    private func handle(_ action: GamepadAction) {",
             "    private func handle(_ action: GamepadAction) {\n"
             '        ParcoursFixture.trace("search receives \\(action)")'),
        ]
        changes["Views/Shell/AppShellView+Startup.swift"] = [
            ("        GameControllerService.shared.onAction = { [weak viewModel, weak router] action in",
             "        GameControllerService.shared.onAction = { [weak viewModel, weak router] action in\n"
             '            ParcoursFixture.trace("shell receives \\(action) search=\\(router?.isSearchPresented == true)")'),
        ]
        changes["Services/GameControllerService.swift"] += [
            ("    private func triggerAction(_ action: GamepadAction) {",
             "    private func triggerAction(_ action: GamepadAction) {\n"
             '        ParcoursFixture.trace("source mapped \\(action)")'),
        ]
    if manettes:
        keyboard = changes.setdefault("Views/OortUI/OortKeyboard.swift", [])
        if not keyboard_diagnostic:
            keyboard.append(("    private func close() {", "    private func close(caller: String = #function) {"))
        keyboard += [
            (
                "    func handle(_ action: GamepadAction) -> Bool {",
                "    func handle(_ action: GamepadAction) -> Bool {\n"
                '        ParcoursFixture.traceAX("keyboard input=\\(action) key=\\(keyboard.focused) open=\\(isOpen) '
                'ownsField=\\(field.map { $0.window?.firstResponder === $0 } ?? false)")',
            ),
            (
                '        isOpen = false\n        text = ""',
                '        ParcoursFixture.axClosed("keyboard closed by \\(caller)")\n'
                '        isOpen = false\n        text = ""',
            ),
        ]
        changes.setdefault("Views/Search/FindGameView.swift", []).extend([
            (
                "        .onChange(of: query) { focused = nil }",
                '        .onDisappear { ParcoursFixture.axClosed("search disappeared") }\n'
                "        .onChange(of: query) { focused = nil }",
            ),
            (
                "        guard let game else { return }\n        SoundEffectService.shared.play(.click)",
                "        guard let game else { return }\n"
                '        ParcoursFixture.traceAX("search picked a result; query length=\\(query.count)")\n'
                "        SoundEffectService.shared.play(.click)",
            ),
        ])
    for relative, replacements in changes.items():
        path = app / relative
        source = path.read_text()
        for before, after in replacements:
            if source.count(before) != 1:
                raise RuntimeError(f"Fixture anchor changed in {relative}: {before}")
            source = source.replace(before, after)
        path.write_text(source)
