import Carbon.HIToolbox
import Foundation
import OortLibrary

/// What each key of a Mac keyboard layout types without modifiers (`UCKeyTranslate`): the on-screen keyboard and the
/// names of the game keys follow it, so an AZERTY Mac reads Z Q S D where the engine's own help says W A S D.
struct MacKeyboardLayout {
    private let layout: Data?

    private init(source: TISInputSource?) {
        guard let source, let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            layout = nil
            return
        }
        layout = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
    }

    /// The layout this Mac types with now.
    static var current: Self { .init(source: TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()) }

    /// The European shape, with one more key beside the left Shift.
    static var isISO: Bool { Int(KBGetLayoutType(Int16(LMGetKbdType()))) == Int(kKeyboardISO) }

    /// A layout macOS ships, enabled or not (`com.apple.keylayout.French`): tests read real layouts with it.
    init?(id: String) {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
              let source = list.first else { return nil }
        self.init(source: source)
        if layout == nil { return nil }
    }

    func typed(_ code: UInt16) -> String? { typed(code, shift: false) }

    private func typed(_ code: UInt16, shift: Bool) -> String? {
        guard let layout else { return nil }
        return layout.withUnsafeBytes { raw -> String? in
            guard let base = raw.baseAddress else { return nil }
            var dead: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(base.assumingMemoryBound(to: UCKeyboardLayout.self), code,
                                        UInt16(kUCKeyActionDisplay), shift ? UInt32(shiftKey >> 8) : 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, characters.count, &length,
                                        &characters)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: characters, count: length)
        }
    }

    var family: KeyboardLayoutFamily { .detect(typed) }

    func name(_ code: UInt16) -> String { GameKeys.name(code, typed: typed) }
    /// The mark on the key itself: a capital only when Shift types it. The é of a French number row stays small.
    func printed(_ code: UInt16) -> String {
        guard let plain = typed(code), plain != plain.uppercased(), typed(code, shift: true) != plain.uppercased() else { return name(code) }
        return plain
    }
    func names(_ codes: [UInt16], separator: String = " ") -> String { GameKeys.names(codes, typed: typed, separator: separator) }

    /// A choice as Settings shows it: « Like this Mac (AZERTY) », or the family's name.
    static func title(_ choice: OnScreenKeyboardChoice, mac: KeyboardLayoutFamily = MacKeyboardLayout.current.family) -> String {
        choice == .likeTheMac ? L10n.format("Like this Mac (%@)", [mac.title]) : choice.family(mac: mac).title
    }
}
