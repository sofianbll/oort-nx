#!/usr/bin/env python3
"""Render the Add Game confirmation offscreen and check its adaptive action bar."""
import argparse
from pathlib import Path

from audit_probe_host import run_host

HOST = r'''
import AppKit
import SwiftUI
@testable import OortLibrary
@testable import OortMac

@MainActor private final class Trace {
    var pieces: [ScreenTracePiece] = []
}

@main struct AddGameDiscardProbe {
    @MainActor static func main() throws {
        let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HOME"]!, isDirectory: true)
        AppData.oortProbeHome.withLock { $0 = home }
        assertFixtureHome()
        NSApplication.shared.setActivationPolicy(.prohibited)
        precondition(NSApplication.shared.activationPolicy() == .prohibited)
        precondition(ButtonPrompts.usesKeyboard(GameControllerService.shared.padInHand))
        precondition(ButtonPrompts.keyboardKey(.a) == .symbol("return") && L10n.text("Return", context: locale) == "Entrée")
        guard case .text(let escape) = ButtonPrompts.keyboardKey(.b), escape.lowercased() == "esc" else {
            preconditionFailure("Expected the Esc key cap")
        }
        L10n.setContext(locale)

        let small = CGSize(width: 928, height: 580)
        let french = ("Continuer les modifications", "Quitter sans enregistrer")
        let short = ("Retour", "Quitter")
        let long = ("Continuer les modifications et conserver toutes les sources sélectionnées",
                    "Quitter maintenant sans enregistrer les modifications en cours")
        let output = home.appendingPathComponent("captures", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
        let dialog = SeleneConfirmDialog.discardSelectedSources(focus: .constant(.cancel), onCancel: {}, onConfirm: {})
        let large = CGSize(width: 1440, height: 900)
        let focusGeometry = try [true, false].flatMap { reduceMotion in
            [try check(dialog, size: small, labels: french, name: "928x580", reduceMotion: reduceMotion, in: output),
             try check(dialog, size: large, labels: french, name: "1440x900", reduceMotion: reduceMotion, in: output),
             try check(fixture(short), size: small, labels: short, name: "row", reduceMotion: reduceMotion, in: output)]
        }
        let wrapped = try check(fixture(long), size: small, labels: long, name: "long-labels", in: output)
        let other = try check(fixture(french, adaptive: false), size: small, labels: french, name: "other-dialog", in: output)
        exit((focusGeometry + [wrapped, other]).allSatisfy { $0 } ? 0 : 1)
    }

    private static let locale = AppLocale(language: .french, region: "FR")

    @MainActor private static func fixture(_ labels: (String, String), adaptive: Bool = true) -> some View {
        SeleneConfirmDialog(title: L10n.text("Discard selected sources?"), message: L10n.text("The files on disk are not changed."),
                            confirmTitle: labels.1, cancelTitle: labels.0, destructive: true, stackPairOnOverflow: adaptive,
                            focus: .constant(.cancel), onCancel: {}, onConfirm: {})
    }

    @MainActor private static func check(_ dialog: some View, size: CGSize, labels: (String, String), name: String,
                                         reduceMotion: Bool = true, in output: URL) throws -> Bool {
        let capture = reduceMotion ? name : "\(name)-motion"
        let trace = Trace()
        var frames: [AnyHashable: CGRect] = [:]
        OortProbeObserver.frame = { frames[$0] = $1 }
        let canvas = SeleneCanvas(size: .init(width: size.width, height: size.height))
        let content = ZStack {
            SeleneTheme.scrim45
            dialog.oortProbeFrame("card")
        }
        .background(Color(red: 0.09, green: 0.13, blue: 0.20))
        .frame(width: size.width, height: size.height)
        .onPreferenceChange(ScreenTraceKey.self) { pieces in MainActor.assumeIsolated { trace.pieces = pieces } }
        .environment(\.screenTrace, true)
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
        .environment(\.nxAppLocale, locale)
        .environment(\.seleneCanvas, canvas)
        .environment(\.seleneShowButtonHints, true)
        .environment(\.seleneReduceMotion, reduceMotion)

        let view = NSHostingView(rootView: content)
        view.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer {
            OortProbeObserver.frame = nil
            window.contentView = nil
            window.close()
        }
        window.layoutIfNeeded()
        let deadline = Date().addingTimeInterval(0.35)
        repeat {
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: min(deadline, .now.addingTimeInterval(0.01)))
        } while Date() < deadline
        precondition(!window.isVisible && !window.isKeyWindow)

        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(capture + ".png"))

        guard let card = frames["card"], let back = frames[SeleneConfirmButton.cancel],
              let discard = frames[SeleneConfirmButton.confirm], let face = frames["focusedPillFace"],
              !back.isEmpty, !discard.isEmpty, !face.isEmpty else {
            print("\(capture): missing buttons, focused face or card \(frames)")
            return false
        }
        let pills = trace.pieces.filter { $0.kind == .pill }
        let hints = trace.pieces.filter { $0.kind == .hint }
        let safe = pills.map(\.text) == [labels.0, labels.1] && pills.first?.focused == true
            && pills.last?.focused == false && pills.last?.destructive == true
            && hints.map(\.text) == [labels.0, "Sélectionner"]
        let tolerance: CGFloat = 2
        let leftGrowth = back.minX - face.minX
        let rightGrowth = face.maxX - back.maxX
        // The row with motion is a positive control: a layout-only measurement would miss this scale.
        let grows = name == "row" && !reduceMotion
        let focusGeometry = grows
            ? leftGrowth > 0 && rightGrowth > 0 && leftGrowth + rightGrowth > tolerance
            : abs(leftGrowth) <= tolerance && abs(rightGrowth) <= tolerance
        let sameRow = abs(back.midY - discard.midY) <= tolerance && back.maxX < discard.minX
        let usefulWidth = card.width - 2 * canvas.u(SeleneTokens.Space.dialogCardInset)
        let fullColumn = back.maxY < discard.minY && abs(back.minX - discard.minX) <= tolerance
            && abs(back.width - usefulWidth) <= tolerance && abs(discard.width - usefulWidth) <= tolerance
        let gap = frames["dialogHints"].map { $0.minY - max(back.maxY, discard.maxY) } ?? 0
        let separated = gap >= canvas.u(SeleneTokens.Space.panel)
        let fitsCard = card.insetBy(dx: -tolerance, dy: -tolerance).contains(back.union(discard))
        let wrapped = min(back.height, discard.height) > canvas.u(SeleneTokens.Space.pillHeight) + tolerance
        let layout: Bool
        switch name {
        case "row": layout = sameRow && separated
        case "long-labels": layout = fullColumn && separated && wrapped
        case "other-dialog": layout = back.maxY < discard.minY && back.minX + tolerance < discard.minX
        default: layout = fullColumn && separated
        }
        let ok = layout && safe && fitsCard && focusGeometry
        print("\(capture): \(ok ? "PASS" : "FAIL") card=\(card) back=\(back) discard=\(discard) " +
              "focusFace=\(face) growth=(\(leftGrowth), \(rightGrowth)) hintGap=\(gap) safe=\(safe)")
        return ok
    }
}
'''


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", nargs="?", type=Path, help="directory to keep the offscreen PNGs")
    output = parser.parse_args().output
    run_host(HOST, capture=output, environment={"OORT_HEADLESS_INPUT": "1"})
