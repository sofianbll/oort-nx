#!/usr/bin/env python3
"""Render every state of the Setup check's Metal card on shared Debug, with facts it is given: no compiler is run."""
from pathlib import Path
from audit_probe_host import run_host
from run_cloud_screens import capture_destination

HOST = r'''
import AppKit
@testable import NxnativeAdapter
@testable import OortMac
import CoreText
@testable import OortLibrary
import SwiftUI

@main struct SetupMetalProbe {
    static let tested = "32023.922", newer = "32023.928"

    @MainActor static func main() async throws {
        let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HOME"]!, isDirectory: true)
        AppData.oortProbeHome.withLock { $0 = home }
        assertFixtureHome()
        suppressProbeNotifications()
        let output = home.appendingPathComponent("captures", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        precondition(CTFontManagerRegisterFontsForURL(home.appendingPathComponent("Selene/Fonts/MaterialIcons-Regular.ttf") as CFURL, .process, nil))
        MoonlightBackdrop.oortProbeStill = true
        let support = AppData.supportRoot
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let settings = AppSettingsStore(fileURL: support.appendingPathComponent("settings.json"))
        settings.settings.interfaceSounds = false
        SoundEffectService.shared.bind(to: settings)

        // Every language: the panel cuts a sentence after two lines, and German is not always the longest.
        for language in AppLanguage.allCases where language != .automatic {
            let locale = AppLocale(language: language, region: nil)
            L10n.setContext(locale)
            // One model per language: the cards keep the words of the language they were made in.
            let app = AppViewModel(settingsStore: settings, catalog: .init(), repository: .init(store: .init(directory: support)))
            app.showSetupCheck = true
            let setup = app.setupCheck
            func metal() -> SetupItem { setup.items.first { $0.id == .metal }! }
            func facts(_ version: String?, _ state: TestedMetal.State, certified: String = tested, untested: Bool = false) -> SetupFacts {
                let pin = app.setup.versions.reference
                var facts = SetupFacts(xcodeStatus: 0, metalVersion: version, certifiedMetal: certified, allowUntested: untested,
                                       engine: .checkout(head: pin, relation: .current, tree: .clean), engineFolder: support, pinnedCommit: pin,
                                       runtimeProblem: nil, keys: .required, keysError: nil, libraryReadable: true, xcodeVersion: "27.3")
                facts.metal = state
                return facts
            }
            func shot(_ name: String, asking: SetupItemID? = nil) throws {
                try render("\(language.rawValue)-\(name)", page: SetupCheckView(viewModel: app, isFirstRun: false)
                    .oortProbeSnapshot(focus: 1, asking: asking), to: output, locale: locale)
            }
            func failed(_ status: Int32, _ words: String, sentence: String? = nil) {
                setup.oortProbeApply(facts(newer, .absent))
                setup.oortProbeMetalWorking(.working(L10n.text("DOWNLOADING…")))
                setup.oortProbeMetalFound(.init(result: CommandResult(status: status, stdout: words, stderr: ""), metalVersion: newer,
                                                state: .absent, failure: sentence))
                precondition(metal().state == .failed && metal().actionTitle == L10n.text("Try again"), "\(metal())")
                setup.oortProbeApply(facts(newer, .absent))
                precondition(metal().state == .failed, "the next probe must not bring Install back")
            }

            setup.oortProbeApply(facts(nil, .absent))
            precondition(setup.items.map(\.id) == SetupItemID.allCases)
            try shot("01-not-installed")
            setup.oortProbeApply(facts(newer, .absent))
            precondition(metal().chip == L10n.text("NOT INSTALLED") && metal().actionTitle == L10n.text("Install"))
            try shot("02-not-installed-other-metal")
            try shot("03-question", asking: .metal)
            setup.oortProbeMetalWorking(.working(L10n.text("DOWNLOADING…"), detail: L10n.format("Asking Apple for Metal %@…", [tested])))
            try shot("04-downloading")
            setup.oortProbeMetalWorking(.working(L10n.text("OPENING…"), detail: L10n.text("macOS checks the Metal compiler before opening it. This takes a few seconds.")))
            try shot("05-opening")
            // What `installMetal` calls when the install ends well: ready at once, announced once.
            setup.oortProbeMetalFound(.init(result: CommandResult(status: 0, stdout: "", stderr: ""), metalVersion: tested,
                                            state: .opened(relay: support), failure: nil))
            precondition(metal().state == .ready && setup.justReady == [.metal], "the sound and the pop are lost")
            setup.oortProbeApply(facts(tested, .opened(relay: support)))
            precondition(metal().state == .ready && setup.justReady.isEmpty)
            setup.oortProbeApply(facts(tested, .closed(version: tested)))
            precondition(metal().state == .ready && metal().actionTitle == nil, "a closed compiler asks for nothing")
            try shot("06-ready")

            failed(70, "The Internet connection appears to be offline.")
            try shot("07-failed-no-network")
            failed(70, "Failed fetching catalog for assetType (com.apple.MobileAsset.MetalToolchain)")
            try shot("08-failed-not-delivered")
            for (name, problem) in [("09-failed-refused", TestedMetal.Problem.refused("x")), ("10-failed-silent", .silent), ("11-failed-late", .late),
                                    ("12-failed-no-space", .noSpace), ("13-failed-other-version", .otherVersion(newer)), ("14-failed-changed", .changed),
                                    ("15-failed-unwritable", .unwritable(folder: "~/Library/Caches/Oort NX/Metal", reason: "x")),
                                    ("19-failed-xcode", .xcode("x")), ("20-failed-not-apples", .notApples)] {
                setup.oortProbeApply(facts(newer, .unavailable(problem)))
                // Two of them only end with a newer Oort NX: the button opens its page.
                let action: SetupItemAction = [.otherVersion(newer), .changed].contains(problem) ? .downloadApp : .openMetal
                precondition(metal().state == .failed && metal().action == action && metal().detail == problem.sentence, "\(metal())")
                try shot(name)
            }
            failed(70, "")
            try shot("16-failed-unknown-cause")
            setup.oortProbeApply(facts(newer, .absent, untested: true))
            try shot("17-ready-override-on")
            setup.oortProbeApply(facts(newer, .unavailable(.unknownVersion("32024.5")), certified: "32024.5"))
            try shot("18-engine-asks-for-an-unknown-metal")
        }
    }

    @MainActor static func render(_ name: String, page: some View, to output: URL, locale: AppLocale) throws {
        let size = CGSize(width: 1344, height: 756)
        let scene = ZStack {
            Rectangle().fill(SeleneTheme.baseGradient)
            page
        }
        .frame(width: size.width, height: size.height)
        .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: size.width, height: size.height)))
        .environment(\.nxAppLocale, locale)
        .environment(\.seleneReduceMotion, true)
        guard let image = ImageRenderer(content: scene).cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: output.appendingPathComponent("\(name).png"))
    }
}
'''


def main():
    run_host(HOST, save_model=True, capture=Path(capture_destination("setup-metal-probe-")).resolve())


if __name__ == "__main__":
    main()
