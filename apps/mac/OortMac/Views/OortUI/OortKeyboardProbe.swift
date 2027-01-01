#if DEBUG
import AppKit
import Combine
import CoreText
import SwiftUI
import OortLibrary

/// Types into real fields with controller actions only, in a window that is never shown.
enum OortKeyboardProbe {
    private final class Draft: ObservableObject {
        @Published var name = ""
        @Published var notes = ""
        var submits = 0
    }

    /// Nothing may ever order it in.
    private final class HiddenWindow: NSWindow {
        override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {}
        override func orderFrontRegardless() {}
        override func makeKeyAndOrderFront(_ sender: Any?) {}
    }

    private struct Fields: View {
        @ObservedObject var draft: Draft
        var body: some View {
            ZStack {
                OortGalleryWallpaper()
                SeleneTheme.scrim45
                VStack {
                    TextField("Name", text: $draft.name).onSubmit { draft.submits += 1 }
                    TextEditor(text: $draft.notes).frame(height: 60)
                    Spacer()
                }
                .frame(width: 500).padding(.top, SeleneTokens.Space.group)
                SeleneHintsBar(left: [HintItem(.b, "Back")]).frame(maxHeight: .infinity, alignment: .bottom)
                    .environment(\.seleneHintsCovered, true)
                OortKeyboardLayer()
            }
        }
    }

    @MainActor static func run(to output: URL) throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let font = URL(fileURLWithPath: "design/Selene/Fonts/MaterialIcons-Regular.ttf")
        precondition(CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil))
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let draft = Draft()
        let size = CGSize(width: 1440, height: 810)
        let presentation = OortKeyboardPresentation.shared
        let controller = CurrentValueSubject<Bool, Never>(true)
        presentation.watchHand(controller)

        // Each with the keys of its family, whatever this Mac's own: the first two letters and the sixth.
        for (language, region, keys, first, second, sixth) in [
            (AppLanguage.french, "FR", OnScreenKeyboardChoice.azerty, "a", "z", "Y"),
            (.german, "DE", .qwertz, "q", "w", "Z"), (.english, "US", .qwerty, "q", "w", "Y"),
        ] {
            let locale = AppLocale(language: language, region: region)
            L10n.setContext(locale)
            presentation.layoutChoice = keys
            draft.name = ""; draft.notes = ""; draft.submits = 0
            let host = NSHostingView(rootView: Fields(draft: draft)
                .frame(width: size.width, height: size.height)
                .environment(\.seleneCanvas, SeleneCanvas(size: .init(size)))
                .environment(\.nxAppLocale, locale)
                .environment(\.seleneReduceMotion, true)
                .environment(\.colorScheme, .dark))
            host.frame = CGRect(origin: .zero, size: size)
            let window = HiddenWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            window.alphaValue = 0
            func settle() {
                for _ in 0..<8 { RunLoop.main.run(until: Date().addingTimeInterval(0.02)); host.layoutSubtreeIfNeeded() }
            }
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            func focus(_ pick: (NSView) -> Bool) {
                window.makeFirstResponder(all(host).first(where: pick))
                settle()
            }
            func capture(_ name: String) throws {
                settle()
                precondition(!window.isVisible, "\(name) showed the window")
                guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent("clavier-\(language.rawValue)-\(name).png"))
            }
            settle()
            presentation.follow(window)
            let isName: (NSView) -> Bool = { $0 is NSTextField && !($0 is NSSecureTextField) && ($0 as! NSTextField).isEditable }

            controller.send(false)
            focus(isName)
            precondition(!presentation.isOpen, "A mouse or a keyboard needs no keys")
            guard let nameEditor = window.firstResponder as? NSTextView, nameEditor.isFieldEditor else {
                preconditionFailure("The fixture must have a focused single-line editor")
            }
            controller.send(true)
            settle()
            let opened = window.firstResponder === nameEditor && presentation.isOpen && !presentation.isSecret
            if !presentation.isOpen {
                // Establish the reverse case independently when opening without refocus is broken.
                window.makeFirstResponder(nil); settle()
                focus(isName)
            }
            let sameEditor = window.firstResponder
            precondition(presentation.isOpen, "The reverse case begins with virtual keys open")
            controller.send(false)
            settle()
            let closed = window.firstResponder === sameEditor && !presentation.isOpen
            print("Single-line field: keys open without refocus=\(opened), close without refocus=\(closed)")
            guard opened && closed else { exit(1) }
            controller.send(true)
            settle()
            precondition(presentation.keyboard.rows[1][5] == .text(sixth), "The keys are not those of \(keys)")
            for action in [GamepadAction.confirm, .navigateRight, .confirm, .contextAction, .rightStickPress, .confirm] {
                precondition(presentation.handle(action))
            }
            settle()
            let typed = "\(first)\(second) \(second.uppercased())"
            precondition(draft.name == typed, "Typed \(draft.name), not \(typed)")
            precondition(presentation.text == typed)
            _ = presentation.handle(.secondaryAction)
            _ = presentation.handle(.tabNext)
            settle()
            precondition(draft.name == "\(first)\(second) " && presentation.keyboard.page == .symbols)
            try capture("symboles")
            _ = presentation.handle(.tabNext)
            _ = presentation.handle(.confirm)
            try capture("accents")
            precondition(presentation.handle(.menu))
            settle()
            precondition(draft.submits == 1 && !presentation.isOpen, "Done submits once and stays closed")
            precondition(!presentation.handle(.navigateDown), "The screen has its buttons back")

            // A secret is never put in a window here: macOS shows its own panel for one, which orders the window in.
            precondition(OortKeyboardPresentation.isSecret(NSSecureTextField()) && !OortKeyboardPresentation.isSecret(NSTextField()))
            window.makeFirstResponder(nil); settle()
            focus(isName)
            precondition(presentation.isOpen, "Coming back to the field opens the keys again")
            precondition(presentation.handle(.cancel))
            settle()
            precondition(!presentation.isOpen && draft.submits == 1 && !(window.firstResponder is NSTextView), "B leaves without submitting")

            controller.send(false)
            focus { ($0 as? NSTextView)?.isFieldEditor == false }
            let notesEditor = window.firstResponder
            precondition(!presentation.isOpen)
            controller.send(true)
            settle()
            precondition(window.firstResponder === notesEditor && presentation.isOpen,
                         "Picking up the controller opens keys without refocusing the multiline field")
            controller.send(false)
            settle()
            precondition(window.firstResponder === notesEditor && !presentation.isOpen,
                         "Picking up the keyboard closes keys without refocusing the multiline field")
            controller.send(true)
            settle()
            _ = presentation.handle(.confirm)
            _ = presentation.handle(.menu)
            settle()
            precondition(draft.notes == first && !presentation.isOpen, "Done never adds a line to a longer text")

            focus(isName)
            presentation.ownKeys = 1
            window.makeFirstResponder(nil); settle()
            focus(isName)
            precondition(!presentation.isOpen, "A screen with its own keys keeps them")
            presentation.ownKeys = 0
            window.makeFirstResponder(nil)
            settle()
            window.contentView = nil
            try quickProfile(keys.family(mac: .qwerty), locale: locale, to: output)
        }
        for language in [AppLanguage.german, .italian, .spanish, .portugueseBrazil, .chineseSimplified] {
            try captureQuickProfile(AppLocale(language: language, region: "US"), to: output)
        }
        print("The on-screen keyboard typed into a field and a text with a controller, in three languages.")
        print("A controller alone created a profile on one screen, in AZERTY, QWERTZ and QWERTY.")
    }

    @MainActor private static func quickEditor(_ profile: LocalProfile, onCancel: @escaping () -> Void = {},
                                    onSave: @escaping (LocalProfile) -> Bool = { _ in true }) -> ProfileEditorView {
        ProfileEditorView(profile: profile, games: [], isNew: true, pad: .init(number: 2, kind: .xbox, live: ControllerLive()),
                          onCancel: onCancel, onSave: onSave)
    }

    /// One editor in a hidden window. Closing empties it first: an old screen must not hear the next one's controller.
    @MainActor private struct QuickStage {
        let host: NSHostingView<AnyView>
        let window: HiddenWindow

        init(_ editor: ProfileEditorView, _ locale: AppLocale, size: CGSize = .init(width: 1440, height: 810)) {
            host = NSHostingView(rootView: AnyView(ZStack { OortGalleryWallpaper(); editor }
                .frame(width: size.width, height: size.height)
                .environment(\.seleneCanvas, SeleneCanvas(size: .init(size)))
                .environment(\.nxAppLocale, locale)
                .environment(\.seleneReduceMotion, true)
                .environment(\.colorScheme, .dark)))
            host.frame = CGRect(origin: .zero, size: size)
            window = HiddenWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            window.alphaValue = 0
            settle()
        }

        func settle() { for _ in 0..<8 { pass() } }

        private func pass() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            host.layoutSubtreeIfNeeded()
        }

        /// One pass between two presses: a name takes about 80, and macOS can stretch each pause tenfold. What is
        /// looked at settles first.
        func send(_ action: GamepadAction) {
            NotificationCenter.default.post(name: .nxProfileInput, object: action)
            pass()
        }

        func capture(_ locale: AppLocale, _ name: String, to output: URL) throws {
            settle()
            precondition(!window.isVisible, "\(name) showed the window")
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?
                .write(to: output.appendingPathComponent("\(locale.language.rawValue)-e2-\(name).png"))
        }

        func close() {
            host.rootView = AnyView(EmptyView())
            settle()
            window.contentView = nil
        }
    }

    /// Only what a controller sends, up to a profile the real store keeps.
    @MainActor private static func quickProfile(_ family: KeyboardLayoutFamily, locale: AppLocale, to output: URL) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("profiles-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) } // ignored: a probe's temporary folder
        let store = LocalProfileStore(directory: folder, settings: AppSettings(), name: "Alex")
        let draft = LocalProfile.quick(look: store.active!.look)
        var cancelled = 0
        var stage = QuickStage(quickEditor(draft, onCancel: { cancelled += 1 }, onSave: { store.update($0) }), locale)
        var keys = OnScreenKeyboard(layout: family)
        // The same moves on a keyboard of that family: other keys on screen would type another name.
        func press(_ key: OnScreenKeyboard.Key) {
            let row = keys.rows.firstIndex { $0.contains(key) }!
            while keys.row != row {
                let down = keys.row < row
                keys.move(down ? .down : .up)
                stage.send(down ? .navigateDown : .navigateUp)
            }
            let column = keys.rows[row].firstIndex(of: key)!
            while keys.column != column {
                let right = keys.column < column
                keys.move(right ? .right : .left)
                stage.send(right ? .navigateRight : .navigateLeft)
            }
            stage.send(.confirm)
        }
        func capital(_ letter: String) { press(.shift); press(.text(letter)); press(.shift) }

        stage.send(.menu)
        precondition(store.profiles.count == 1, "A profile needs a name")
        try stage.capture(locale, "sans-nom", to: output)
        capital("Z"); press(.text("O"))
        stage.send(.tabPrevious); keys.turnPage(-1)
        press(.text("É"))
        stage.send(.tabNext); keys.turnPage()
        stage.send(.contextAction)
        capital("Y"); press(.text("A")); press(.text("M")); press(.text("Q"))
        stage.send(.secondaryAction)
        try stage.capture(locale, "nom-ecrit", to: output)
        press(.done)
        precondition(store.profiles.count == 2, "\(family): Done must create the profile from its name alone")
        let saved = store.profiles[1]
        precondition(saved.id == draft.id && saved.name == "Zoé Yam", "\(family): typed \(saved.name)")
        precondition(saved.avatar == draft.avatar && saved.look == draft.look && cancelled == 0)
        precondition(LocalProfileStore(directory: folder, settings: AppSettings(), name: "Alex").profiles.map(\.name) == ["Alex", "Zoé Yam"],
                     "The profile must be on disk")
        stage.close()

        stage = QuickStage(quickEditor(draft, onCancel: { cancelled += 1 }), locale)
        stage.send(.cancel)
        precondition(cancelled == 1, "B leaves at once while nothing is typed")
        stage.send(.confirm)
        stage.send(.cancel)
        precondition(cancelled == 1, "B asks before a typed name is lost")
        try stage.capture(locale, "retour", to: output)
        stage.send(.confirm) // Keep editing.
        stage.send(.cancel); stage.send(.navigateRight); stage.send(.confirm)
        precondition(cancelled == 2)
        stage.close()
    }

    @MainActor private static func captureQuickProfile(_ locale: AppLocale, to output: URL) throws {
        L10n.setContext(locale)
        var profile = LocalProfile.quick(look: .init(AppSettings()))
        profile.name = "Léa"
        for (name, size) in [("large", CGSize(width: 1440, height: 810)), ("etroit", .init(width: 1100, height: 700))] {
            let stage = QuickStage(quickEditor(profile), locale, size: size)
            try stage.capture(locale, name, to: output)
            stage.close()
        }
    }
}
#endif
