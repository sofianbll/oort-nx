#!/usr/bin/env python3
"""The badges of invented mods in their four states: the real Mods band, a mod's page, Options › Mods and its question,
read as VoiceOver meets them. No window, no network, no real game. OORT_MOD_BADGES_CAPTURES=<folder> keeps the frames."""
from pathlib import Path
import os

from audit_probe_host import run_host
from run_protected_builds import FIXTURE
from screen_host import package_name

HOST = r'''
import AppKit
import CoreText
import SwiftUI
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

/// GameBanana, as far as these mods go: any other request finds nothing.
final class FakeGameBanana: URLProtocol {
    static let tags = [1: #"[{"_sTitle": "Game Version", "_sValue": "1.2.0"}]"#, 6: #"[{"_sTitle": "Game Version", "_sValue": "1.1.0 to 1.3.0"}]"#]
    static let names = [1: "Tall grass", 2: "60 FPS", 5: "Harbor music", 6: "Winter clothes"]
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!.absoluteString
        var body: Data?
        if url.contains("_nPage=1&"), url.contains("Mod") {
            let rows = Self.names.sorted { $0.key < $1.key }.map { #"{"_idRow": \#($0.key), "_sName": "\#($0.value)", "_aSubmitter": {"_sName": "Marlow"}}"# }
            body = Data(#"{"_aMetadata": {"_bIsComplete": true}, "_aRecords": [\#(rows.joined(separator: ","))]}"#.utf8)
        } else if url.contains("itemid=") {
            body = Data(#"[["romfs/a.bin"]]"#.utf8)
        } else if let id = Self.names.keys.first(where: { url.contains("Mod/\($0)/ProfilePage") }) {
            body = Data(#"""
            {"_idRow": \#(id), "_sName": "\#(Self.names[id]!)", "_sProfileUrl": "https://gamebanana.com/mods/\#(id)", "_aSubmitter": {"_sName": "Marlow"},
             "_aGame": {"_idRow": 6376}, "_sVersion": "1.0.1", "_tsDateUpdated": 1790000000, "_sText": "Taller grass in every field.",
             "_aPreviewMedia": {"_aImages": [{"_sBaseUrl": "https://images.gamebanana.com/img/ss/mods", "_sFile": "\#(id).jpg", "_sFile220": "220-\#(id).jpg"}]},
             "_aTags": \#(Self.tags[id] ?? "[]"),
             "_aFiles": [{"_idRow": \#(id * 10 + 1), "_sFile": "mod-1.0.1.zip", "_nFilesize": 2400000, "_tsDateAdded": 1790000000,
                          "_sDownloadUrl": "https://gamebanana.com/dl/\#(id * 10 + 1)", "_sMd5Checksum": "x"}]}
            """#.utf8)
        } else if url.contains("images.gamebanana.com") {
            let art = NSImage(size: .init(width: 530, height: 300), flipped: false) { frame in
                NSGradient(starting: .systemPurple, ending: .systemTeal)!.draw(in: frame, angle: CGFloat(url.count * 37 % 360))
                return true
            }
            body = NSBitmapImageRep(data: art.tiffRepresentation!)!.representation(using: .png, properties: [:])
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: body == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct ModBadges {
    /// What VoiceOver says of each element. SwiftUI's nodes answer the accessibility selectors without the protocol.
    @MainActor static func spoken(_ object: NSObject) -> [String] {
        func value(_ key: String) -> Any? { object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil }
        let label = [value("accessibilityLabel"), value("accessibilityValue")].compactMap { $0 as? String }.filter { !$0.isEmpty }.joined(separator: " | ")
        return (label.isEmpty ? [] : [label]) + ((value("accessibilityChildren") as? [NSObject]) ?? []).flatMap(spoken)
    }

    @MainActor static func settle(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    @MainActor static func main() async throws {
        suppressProbeNotifications()
        assertFixtureHome()
        URLProtocol.registerClass(FakeGameBanana.self)
        let fm = FileManager.default, home = URL(fileURLWithPath: NSHomeDirectory())
        let output = home.appendingPathComponent("captures")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        CTFontManagerRegisterFontsForURL(home.appendingPathComponent("Selene/Fonts/MaterialIcons-Regular.ttf") as CFURL, .process, nil)
        (NSApp as NSObject).perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")

        let (vm, settings, root) = try makeModel("mod-badges")
        try readyEngine(vm, root)
        vm.showSetupCheck = false
        let title = "0100000000001000"
        let app = root.appendingPathComponent("Applications/Amber Station.app")
        try fm.createDirectory(at: app.appendingPathComponent("Contents/Resources/dm"), withIntermediateDirectories: true)
        func install(_ version: String?) throws {
            var info: [String: Any] = ["CFBundleIdentifier": "local.fixture.mods", "DMTitleID": title, "DMSettings": [Any]()]
            info["CFBundleShortVersionString"] = version
            try (info as NSDictionary).write(to: app.appendingPathComponent("Contents/Info.plist"))
        }
        try install("1.1.0")
        var fixture = PortedGame(name: "Amber Station", url: app, platform: .macApp, sizeBytes: 1_000, modificationDate: .now, titleId: title)
        fixture.status = .built
        vm.applyCatalog(try vm.catalogRepository.mergeNXNative(scanned: [fixture], enableSource: true))
        let game = vm.libraryGames.first { $0.titleId == title }!
        let store = vm.modStore(for: game)!
        for (name, id) in [("Tall grass", 1), ("60 FPS", 2), ("Red sails", nil), ("Other camera", 4), ("Harbor music", 5)] as [(String, Int?)] {
            let tree = root.appendingPathComponent("files/\(name)/romfs")
            try fm.createDirectory(at: tree, withIntermediateDirectories: true)
            try Data(name.utf8).write(to: tree.appendingPathComponent("a.bin"))
            try store.adopt(romfs: tree, exefs: nil, name: name, record: ModRecord(folderName: name, isOn: true, gameBananaModID: id))
        }
        let day = Date(timeIntervalSince1970: 1_796_731_200) // 8 December 2026
        func tried(_ name: String, works: Bool) async throws {
            try await ModTrials.shared.record(works: works, folderName: name, in: store, app: app, build: nil, online: false, date: day)
        }
        try await tried("60 FPS", works: true)
        try install("1.2.0")
        try await tried("Tall grass", works: true)
        try await tried("Other camera", works: false)
        try await tried("Harbor music", works: true)
        let kept = try Data(contentsOf: ModTrials.file(for: store))
        try fm.removeItem(at: store.modsFolder.appendingPathComponent("Harbor music")) // Removed in the Finder.
        try store.sync()
        try GameBananaServices.shared.matches.set(.game(id: 6376, name: "Amber Station", profileURL: URL(string: "https://gamebanana.com/games/6376")!), titleID: title)

        func show(_ view: some View, _ locale: AppLocale, _ size: CGSize, zoom: CGFloat = 1, _ body: (NSView) async throws -> Void) async throws {
            L10n.setContext(locale)
            let host = NSHostingView(rootView: ZStack { Color.black; view }.environment(\.nxAppLocale, locale)
                .environment(\.seleneReduceMotion, true).environment(\.colorScheme, .dark).seleneCanvasRoot(zoom: zoom))
            host.frame.size = size
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            window.layoutIfNeeded()
            await settle(1.5)
            try await body(host)
            precondition(!window.isVisible)
            window.contentView = nil
            await settle(0.2)
        }
        func shot(_ view: NSView, _ name: String) throws {
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("\(name)-\(L10n.context.language.rawValue).png"))
        }
        func expect(_ view: NSView, _ parts: [String], _ why: String, absent: Bool = false) {
            let said = spoken(view)
            precondition(said.contains { line in parts.allSatisfy(line.contains) } != absent, "\(why): \(parts) in\n" + said.joined(separator: "\n"))
        }
        func press(_ name: Notification.Name, _ actions: GamepadAction...) async {
            for action in actions {
                NotificationCenter.default.post(name: name, object: action)
                await settle(0.4)
            }
        }
        let english = AppLocale(language: .english, region: "US"), french = AppLocale(language: .french, region: "FR")
        let options = Notification.Name.nxGameOptionsGamepadAction, page = Notification.Name.nxDetailGamepadAction

        // MARK: Options › Mods
        func panel(_ locale: AppLocale, small: Bool = false, _ body: (NSView) async throws -> Void) async throws {
            vm.gameForSettingsSheet = game
            try await show(ModsPanel(viewModel: vm, game: game, online: false, onRebuild: {}, onClose: {}), locale,
                           small ? .init(width: 1120, height: 630) : .init(width: 1280, height: 800), zoom: small ? 1.25 : 1, body)
            vm.gameForSettingsSheet = nil
        }
        try await panel(french) { view in
            expect(view, ["Tall grass", "Vérifié · 1.2.0", "Essayé le 8 décembre"], "verified")
            expect(view, ["60 FPS", "À revérifier", "Le jeu est passé de 1.1.0 à 1.2.0 depuis ton essai"], "to check again")
            expect(view, ["Red sails", "Pas essayé"], "never tried")
            expect(view, ["Other camera", "Ne marche pas", "sans effet"], "not working")
            try shot(view, "options")
            // The second mod is asked about, answered no, then yes: its badge follows, and the focus stays on it.
            await press(options, .navigateDown, .secondaryAction)
            expect(view, ["60 FPS, avec Amber Station 1.2.0.", "Ta réponse reste sur cet ordinateur."], "the question says the version")
            try shot(view, "options-dialogue")
            await press(options, .cancel)
            expect(view, ["60 FPS", "À revérifier"], "Cancel keeps the badge")
            await press(options, .secondaryAction, .navigateLeft, .confirm)
            expect(view, ["60 FPS", "Ne marche pas", "sans effet"], "the answer changes the badge")
            await press(options, .secondaryAction, .confirm)
            expect(view, ["60 FPS", "Vérifié · 1.2.0"], "another answer replaces it")
            await press(options, .confirm)
            precondition(store.mods().filter { !$0.isOn }.map(\.folderName) == ["60 FPS"], "A still switches the focused mod")
            await press(options, .secondaryAction)
            expect(view, ["Active ce mod et joue avant de répondre."], "an inactive mod is not asked about")
            await press(options, .confirm, .navigateRight)
            precondition(store.mods().allSatisfy(\.isOn) && store.mods().map(\.folderName)[2] == "60 FPS", "Right still moves the mod")
            await press(options, .navigateLeft)
        }
        let answered = await ModTrials().state(of: "60 FPS", in: store, app: app, build: nil)
        precondition(answered.mark == .verified, "the answer is on disk: \(answered)")
        try await panel(english) { view in
            expect(view, ["Tall grass", "Verified · 1.2.0", "Tried on December 8"], "verified")
            try shot(view, "options")
            await press(options, .secondaryAction)
            try shot(view, "options-dialogue")
        }
        // An answer given just before leaving is kept.
        try await panel(french) { _ in
            await press(options, .navigateDown, .navigateDown, .secondaryAction)
            NotificationCenter.default.post(name: options, object: GamepadAction.confirm)
        }
        await settle(0.5)
        let last = await ModTrials().state(of: "Red sails", in: store, app: app, build: nil)
        precondition(last.mark == .verified, "leaving does not drop the answer: \(last)")
        try kept.write(to: ModTrials.file(for: store))
        try store.setOn(false, folderName: "Other camera")
        try install(nil)
        try await panel(french) { view in
            expect(view, ["Red sails", "La version de ce jeu est inconnue"], "the row says why")
            await press(options, .secondaryAction)
            expect(view, ["Ça marche ?"], "no question without a version", absent: true)
            try shot(view, "options-sans-version")
        }
        try install("1.2.0")
        try await panel(french, small: true) { view in
            await press(options, .navigateDown, .navigateDown)
            try shot(view, "options-125")
            await press(options, .secondaryAction)
            try shot(view, "options-dialogue-125")
        }

        // MARK: The band and a mod's page
        for locale in [french, english] {
            func say(_ fr: String, _ en: String) -> String { locale == french ? fr : en }
            let verified = say("Vérifié", "Verified")
            try await show(GameDetailView(viewModel: vm, setup: vm.setup, store: vm.store, router: AppRouter(), settings: settings,
                                          playSessions: PlaySessionStore(), runningGames: RunningGameMonitor(), artwork: ArtworkStore(), game: game),
                           locale, .init(width: 1920, height: 1080)) { view in
                await press(page, .navigateDown, .navigateDown) // Past Details, onto the band.
                await settle(1.5)
                expect(view, ["Tall grass,", ", \(verified)"], "an installed mod's tile")
                expect(view, ["60 FPS", say("À revérifier", "Check again")], "a mod to check again")
                expect(view, ["Other camera", say("Ne marche pas", "Does not work")], "a mod that does not work")
                expect(view, ["Red sails", say("Pas essayé", "Not tried")], "a mod never tried")
                expect(view, ["Winter clothes", say("Pas essayé", "Not tried")], "never tried nor installed: no badge", absent: true)
                expect(view, ["Harbor music", verified], "a mod tried, then removed")
                try shot(view, "bande")
                await press(page, .secondaryAction)
                expect(view, ["Tall grass,", ", \(verified)"], "the filter keeps what is verified")
                expect(view, ["60 FPS"], "the filter hides the rest", absent: true)
                try shot(view, "bande-filtre")
                // Installed, Manage mods, then its GameBanana page.
                await press(page, .navigateRight, .navigateRight, .confirm)
                expect(view, [say("Vérifié avec ta version", "Verified with your version"), "Amber Station 1.2.0", say("L’auteur le prévoit pour la 1.2.0.", "The author made it for 1.2.0.")], "the mod's page")
                try shot(view, "fiche")
                await press(page, .cancel, .secondaryAction)
                expect(view, ["Winter clothes"], "X leaves the filter")
                try store.setOn(true, folderName: "Other camera")
                try fm.moveItem(at: ModTrials.file(for: store), to: root.appendingPathComponent("trials.json"))
                NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
                await settle(0.6)
                await press(page, .secondaryAction)
                expect(view, [say("Aucun mod n’est encore vérifié pour ta version.", "No mod is verified for your version yet.")], "the empty filter")
                try shot(view, "bande-filtre-vide")
                await press(page, .navigateRight, .confirm)
                expect(view, ["Winter clothes"], "its tile leads back to All")
                try fm.moveItem(at: root.appendingPathComponent("trials.json"), to: ModTrials.file(for: store))
                try store.setOn(false, folderName: "Other camera")
            }
        }
        print("Mod badges: four states, the filter, the mod's page and the question, as VoiceOver reads them.")
    }
}
'''

if __name__ == "__main__":
    captures = os.environ.get("OORT_MOD_BADGES_CAPTURES")
    run_host(HOST + FIXTURE, save_model=True, environment={"OORT_HEADLESS_INPUT": "1"}, package_name=package_name(),
             capture=Path(captures) if captures else None)
