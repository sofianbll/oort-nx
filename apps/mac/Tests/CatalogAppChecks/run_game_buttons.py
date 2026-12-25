#!/usr/bin/env python3
"""Use the real buttons card with synthetic controllers. No window, game, sound or hardware input."""
import os
from pathlib import Path
import sys

from audit_probe_host import run_host

HOST = r'''
import AppKit
import Combine
import SwiftUI
import OortLibrary
import NxnativeAdapter
@testable import OortMac

@MainActor
func exercise() throws {
    let controllers: [ConnectedController] = [
        .init(id: "pro", name: "Pro Controller", kind: .nintendoSwitch, modelKey: "pro",
              identity: .sameModelCannotTellApart, status: .init()),
        .init(id: "xbox", name: "Xbox", kind: .xbox, modelKey: "xbox",
              identity: .sameModelCannotTellApart, status: .init()),
        .init(id: "ps", name: "DualSense", kind: .playstation, modelKey: "dualsense",
              identity: .sameModelCannotTellApart, status: .init()),
    ]
    let tabs = GameButtonsModel.tabs(controllers, pad: .nxnative)
    precondition(tabs.map(\.needsTranslation) == [false, true, true])
    precondition(tabs.map(\.rightButton) == ["A", "B", "○"])
    // A and B traded: each letter on the button that sends it, and nothing said of a Switch's places.
    var controls = GameControls()
    controls.move(.a, to: .b)
    let traded = GameButtonsModel(gameName: "Solar Garden", tabs: GameButtonsModel.tabs(controllers, pad: .nxnative, controls: controls),
                                  unseen: ["xbox"], stop: { _ in }, answer: { _ in })
    precondition(traded.tabs.map { tab in tab.matches.first { $0.game == "A" }?.held } == ["B", "A", "✕"])
    precondition(traded.tabs.map(\.needsTranslation) == [true, true, true])
    precondition(traded.tabs.map(\.rightButton) == [nil, nil, nil])
    var stopped: [String] = []
    var answers: [GameButtonsModel.Answer] = []
    let model = GameButtonsModel(gameName: "Solar Garden", tabs: tabs, unseen: ["xbox", "ps"],
                                 stop: { stopped.append($0) }, answer: { answers.append($0) })
    model.name(["pro": "Alex", "xbox": "Camille"])
    precondition(model.selected == "xbox" && model.focus == .play)
    var steps: [CGFloat] = []
    let reading = model.readingScroll.sink { steps.append($0) }
    for action: GamepadAction in [.navigateDown, .navigateUp] { model.handle(action) }
    precondition(steps == [1, -1] && model.focus == .play && model.selected == "xbox")
    reading.cancel()
    model.handle(.contextAction)
    precondition(model.selected == "ps", "Y advances to the next player")
    model.handle(.tabPrevious)
    precondition(model.selected == "xbox", "The left shoulder returns to the previous player")

    if CommandLine.arguments.contains("--capture") {
        let largeText = CommandLine.arguments.contains("--large-text")
        let output = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("captures")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let live = ControllerLive()
        for language in [AppLanguage.french, .english, .german] {
            let locale = AppLocale(language: language, region: nil)
            L10n.setContext(locale)
            for (model, id, width, scheme) in [(model, "xbox", 1070.0, ColorScheme.dark), (model, "ps", 780.0, ColorScheme.light),
                                               (traded, "xbox", 1070.0, ColorScheme.dark), (traded, "pro", 780.0, ColorScheme.light)] {
                model.select(id)
                let size = CGSize(width: width, height: width * 9 / 16)
                let view = SeleneOverlay(style: .dialog) { GameButtonsCardView(model: model, live: { _ in live }) }
                    .environment(\.nxAppLocale, locale)
                    .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: size.width, height: size.height)))
                    .environment(\.seleneReduceMotion, true)
                    .environment(\.colorScheme, scheme)
                    .environment(\.dynamicTypeSize, largeText ? .accessibility4 : .large)
                    .frame(width: size.width, height: size.height)
                    .background(scheme == .dark ? Color.black : Color.white)
                let name = "buttons-\(language.rawValue)-\(id)-\(Int(width))" + (model === traded ? "-traded" : "")
                try capture(view, size: size, output: output, name: name,
                            scroll: largeText && language == .german ? { model.handle(.navigateDown) } : nil)
            }
        }
    }

    model.select("xbox")
    model.handle(.navigateRight)
    precondition(model.focus == .stop)
    model.handle(.confirm)
    precondition(stopped == ["xbox"] && answers.isEmpty && model.selected == "ps" && model.focus == .play)
    model.handle(.cancel)
    model.handle(.confirm)
    precondition(answers == [.back], "B cancels exactly once; a stale A cannot launch")

    let play = GameButtonsModel(gameName: "Solar Garden", tabs: tabs, unseen: ["ps"],
                                stop: { _ in preconditionFailure("Play must not opt out") }, answer: { answers.append($0) })
    play.handle(.confirm)
    play.handle(.confirm)
    precondition(answers == [.back, .play], "A launches once, without a hold")
    print("Buttons card: Xbox, DualSense, Switch Pro, focus, player tabs, opt-out, Back, single Play and traded buttons passed.")
}

@MainActor
func capture<V: View>(_ view: V, size: CGSize, output: URL, name: String, scroll: (() -> Void)?) throws {
    let bounds = CGRect(origin: .zero, size: size)
    let host = NSHostingView(rootView: view)
    host.frame = bounds
    let window = NSWindow(contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.contentView = nil; window.close() }

    func picture() throws -> Data {
        precondition(!window.isVisible)
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            throw CocoaError(.fileWriteUnknown)
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return png
    }

    let top = try picture()
    try top.write(to: output.appendingPathComponent(name + ".png"))
    if let scroll {
        scroll()
        let lower = try picture()
        precondition(lower != top, "Down must change the rendered reading area")
        try lower.write(to: output.appendingPathComponent(name + "-scrolled.png"))
    }
}

@main struct GameButtonsProbe {
    @MainActor static func main() throws {
        assertFixtureHome()
        precondition(ProcessInfo.processInfo.environment["OORT_HEADLESS_INPUT"] == "1")
        NSApplication.shared.setActivationPolicy(.prohibited)
        try exercise()
    }
}
'''


if __name__ == "__main__":
    capture = os.environ.get("OORT_GAME_BUTTONS_CAPTURE")
    arguments = ("--capture",) if capture else ()
    if capture and "--large-text" in sys.argv[1:]:
        arguments += ("--large-text",)
    run_host(HOST, capture=Path(capture).resolve() if capture else None,
             arguments=arguments,
             environment={"OORT_HEADLESS_INPUT": "1"})
