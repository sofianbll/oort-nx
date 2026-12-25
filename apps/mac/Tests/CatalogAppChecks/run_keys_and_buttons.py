#!/usr/bin/env python3
"""Change a key and a button on the real screen, with synthetic controllers. No window, game, sound or hardware input.

OORT_KEYS_AND_BUTTONS_CAPTURE=<folder> keeps the pictures to compare with the reviewed boards."""
import os
from pathlib import Path

from audit_probe_host import run_host

HOST = r'''
import AppKit
import SwiftUI
import OortLibrary
import NxnativeAdapter
@testable import OortMac

final class FakeSource: ControllerSource {
    var onEvent: ((ControllerSourceEvent) -> Void)?
    func start() {}
    func stop() {}
    func select(_ id: ObjectIdentifier?) -> Bool { true }
}

/// The settings draft the screen writes to, and the controllers connected while it is open.
@MainActor final class Draft: ObservableObject {
    @Published var controls = GameControls()
    @Published var pads: [KeysAndButtonsView.Pad] = []
}

struct Screen: View {
    @ObservedObject var draft: Draft
    let onKeyboard: Bool
    let controller: GameControllerService
    let onClose: () -> Void

    var body: some View {
        KeysAndButtonsView(pads: draft.pads, onKeyboard: onKeyboard, controls: $draft.controls, mac: azerty, iso: true,
                           controller: controller, canHandleInput: { true }, onClose: onClose)
    }
}

/// The board's Mac, whatever this one types on.
@MainActor let azerty = MacKeyboardLayout(id: "com.apple.keylayout.French")!

@MainActor func spin(_ host: NSView) {
    for _ in 0..<4 {
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        host.layoutSubtreeIfNeeded()
    }
    precondition(host.window?.isVisible == false)
}

@MainActor func picture(_ host: NSView) -> NSBitmapImageRep {
    spin(host)
    let size = host.bounds.size
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    host.cacheDisplay(in: host.bounds, to: image)
    return image
}

@main struct KeysAndButtonsProbe {
    @MainActor static func main() throws {
        assertFixtureHome()
        precondition(ProcessInfo.processInfo.environment["OORT_HEADLESS_INPUT"] == "1")
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output = CommandLine.arguments.contains("--capture")
            ? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("captures") : nil
        if let output {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let font = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Selene/Fonts/MaterialIcons-Regular.ttf")
            precondition(CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil), "No icon font at \(font.path)")
        }

        let source = FakeSource()
        let controller = GameControllerService(gcSource: source, hidSource: FakeSource())
        let handles = [NSObject(), NSObject(), NSObject(), NSObject()]
        let names: [(String, GamepadBrand)] = [("Pro Controller", .nintendoSwitch), ("Xbox Wireless Controller", .xbox),
                                               ("PowerA Wired Controller", .nintendoSwitch),
                                               ("DualSense Wireless Controller", .playstation)]
        for (handle, name) in zip(handles, names) {
            source.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(handle), name: name.0, brand: name.1)))
        }
        let owners = [1: "Alex", 2: "Camille"]
        let pads = KeysAndButtonsView.Pad.connected(controller.connectedControllers, plan: nil, keyboardOwnsPlayerOne: false) {
            $0.flatMap { owners[$0] }
        }
        precondition(pads.map(\.name) == ["Pro Controller", "Xbox", "PowerA", "PlayStation"] && pads.map(\.number) == [1, 2, 3, 4], "\(pads)")
        controller.onAction = { NotificationCenter.default.post(name: .nxControlsGamepadAction, object: $0) }

        for language in [AppLanguage.french, .english, .german, .chineseSimplified] {
            let locale = AppLocale(language: language, region: nil)
            L10n.setContext(locale)
            for (label, size) in [("large", CGSize(width: 1440, height: 1000)), ("etroit", CGSize(width: 800, height: 640))] {
                try walk(controller, source, handles.map(ObjectIdentifier.init), pads, locale: locale, size: size) { name, host in
                    let image = picture(host)
                    if let output {
                        try image.representation(using: .png, properties: [:])!
                            .write(to: output.appendingPathComponent("\(language.rawValue)-\(label)-\(name).png"))
                    }
                    return image.representation(using: .png, properties: [:])!
                }
            }
        }
        withExtendedLifetime(handles) {}
        print("Keys and buttons: a key and a button changed on the real screen and given back by its own Reset button, "
              + "a controller connected while the page is open, and Create for −.")
    }

    /// The controller's page, a button changed and given back; then the keyboard's, a key changed and given back; then
    /// a controller connected while the page is open, and a PlayStation controller's Create.
    @MainActor static func walk(_ controller: GameControllerService, _ source: FakeSource, _ handles: [ObjectIdentifier],
                                _ pads: [KeysAndButtonsView.Pad], locale: AppLocale, size: CGSize,
                                _ shot: (String, NSView) throws -> Data) throws {
        let draft = Draft(), xbox = handles[1], dualSense = handles[3]
        var closed = 0
        func press(_ button: ControllerButton, on pad: ObjectIdentifier) {
            for down in [true, false] {
                source.onEvent?(.input(pad, .button(button, down)))
                RunLoop.main.run(until: Date().addingTimeInterval(0.03))
            }
        }
        func act(_ actions: GamepadAction...) {
            for action in actions {
                NotificationCenter.default.post(name: .nxControlsGamepadAction, object: action)
                RunLoop.main.run(until: Date().addingTimeInterval(0.03))
            }
        }
        /// Down past the drawing and its two buttons to the last of the four lines below, back up to Change, then Reset.
        let toReset = [GamepadAction](repeating: .navigateDown, count: 14) + [GamepadAction](repeating: .navigateUp, count: 4)
            + [.navigateRight, .confirm]
        /// The screen's own Reset gives everything back: nothing here touches the draft.
        func reset(_ press: (GamepadAction) -> Void) {
            precondition(draft.controls != GameControls(), "Nothing to give back")
            toReset.forEach(press)
            precondition(draft.controls == GameControls(), "Reset kept \(draft.controls)")
        }
        func show(_ onKeyboard: Bool, _ connected: [KeysAndButtonsView.Pad],
                  _ steps: @MainActor (NSView, NSWindow) throws -> Void) throws {
            draft.pads = connected
            let host = NSHostingView(rootView: AnyView(
                Screen(draft: draft, onKeyboard: onKeyboard, controller: controller) { closed += 1 }
                    .environment(\.nxAppLocale, locale).environment(\.seleneReduceMotion, true).seleneCanvasRoot()))
            host.frame.size = size
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.contentView = nil; window.close() }
            spin(host)
            try steps(host, window)
            // The screen leaves, so it stops listening before the next one opens.
            host.rootView = AnyView(EmptyView())
            spin(host)
        }

        try show(false, pads) { host, _ in
            act(.tabNext)
            source.onEvent?(.input(xbox, .button(.a, true)))
            _ = try shot("manette", host)
            source.onEvent?(.input(xbox, .button(.a, false)))
            let before = try shot("manette-repos", host)
            // Seeing A light up starts nothing; choosing it on the drawing does.
            act(.navigateDown, .confirm)
            _ = try shot("manette-attend", host)
            // B is the new button here, never Back.
            press(.b, on: xbox)
            precondition(closed == 0 && draft.controls.padMapValue == "A=B,B=A", draft.controls.padMapValue ?? "nothing changed")
            let after = try shot("manette-changee", host)
            precondition(after != before, "The new button does not show")
            reset { act($0) }
        }

        @MainActor func key(_ code: UInt16, down: Bool = true, in window: NSWindow) {
            let event = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, characters: "",
                                         charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
            NSApplication.shared.sendEvent(event)
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
        try show(true, pads) { host, window in
            key(38, in: window)
            _ = try shot("clavier", host)
            key(38, down: false, in: window)
            // Down chooses A, the first of the buttons; the press waits for its key.
            act(.navigateDown, .confirm)
            _ = try shot("clavier-attend", host)
            key(4, in: window)
            key(4, down: false, in: window)
            precondition(draft.controls.keyMapValue == "A=4", draft.controls.keyMapValue ?? "nothing changed")
            _ = try shot("clavier-changee", host)
            reset { act($0) }
        }

        // The Mac's arrows reach every button of a controller connected after the page opened.
        draft.controls.move(.a, to: .b)
        try show(false, [pads[0]]) { host, window in
            draft.pads = [pads[0], pads[1]]
            spin(host)
            let codes: [GamepadAction: UInt16] = [.navigateDown: 125, .navigateUp: 126, .navigateRight: 124, .confirm: 36]
            key(14, in: window)
            reset { key(codes[$0]!, in: window) }
        }

        // The game reads − on Create. The touchpad is Oort's own shortcut: it answers nothing here.
        try show(false, [pads[3]]) { host, _ in
            act(.navigateDown, .confirm)
            press(.view, on: dualSense)
            precondition(draft.controls == GameControls(), "The touchpad took a button: \(draft.controls)")
            press(.capture, on: dualSense)
            precondition(draft.controls.padMapValue == "B=Minus,Minus=B", draft.controls.padMapValue ?? "Create answered nothing")
            _ = try shot("manette-create", host)
            reset { act($0) }
        }
        precondition(closed == 0)
    }
}
'''


if __name__ == "__main__":
    capture = os.environ.get("OORT_KEYS_AND_BUTTONS_CAPTURE")
    run_host(HOST, capture=Path(capture).resolve() if capture else None,
             arguments=("--capture",) if capture else (), environment={"OORT_HEADLESS_INPUT": "1"})
