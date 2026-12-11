import Foundation

/// The family of a Mac keyboard's letters. What the keys at the places of Q, W and Y type decides it, so a Belgian or a
/// Swiss layout falls in the family it looks like.
public enum KeyboardLayoutFamily: String, Codable, CaseIterable, Sendable {
    case qwerty, azerty, qwertz

    public var title: String { rawValue.uppercased() }

    /// `typed` gives what the key with this ANSI key code types without modifiers on the Mac's layout.
    public static func detect(_ typed: (UInt16) -> String?) -> Self {
        func at(_ code: UInt16) -> String? { typed(code)?.lowercased() }
        if at(GameKeys.qPlace) == "a", at(GameKeys.wPlace) == "z" { return .azerty }
        if at(GameKeys.yPlace) == "z" { return .qwertz }
        return .qwerty
    }

    /// The on-screen keyboard's letter rows, under the digits; every family has the same keys.
    var letterRows: [String] {
        switch self {
        case .qwerty: ["QWERTYUIOP", "ASDFGHJKL'", "ZXCVBNM-."]
        case .azerty: ["AZERTYUIOP", "QSDFGHJKLM", "WXCVBN'-."]
        case .qwertz: ["QWERTZUIOP", "ASDFGHJKL'", "YXCVBNM-."]
        }
    }
}

/// What the on-screen keyboard follows: the Mac's own layout, or a family the player picked.
public enum OnScreenKeyboardChoice: String, Codable, CaseIterable, Sendable {
    case likeTheMac, qwerty, azerty, qwertz

    public func family(mac: KeyboardLayoutFamily) -> KeyboardLayoutFamily {
        switch self {
        case .likeTheMac: mac
        case .qwerty: .qwerty
        case .azerty: .azerty
        case .qwertz: .qwertz
        }
    }

    public func stepped(_ step: Int) -> Self {
        let options = Self.allCases
        let index = options.firstIndex(of: self) ?? 0
        return options[(index + step % options.count + options.count) % options.count]
    }
}

/// The engine's game keys (nxnative `front_mac.m`, `key_bit`). It reads a key by its place (`keyCode`), not by its
/// letter: on an AZERTY Mac the left stick is under Z Q S D, where a QWERTY Mac has W A S D.
public enum GameKeys {
    /// ANSI key codes, named by the letter a US keyboard has there.
    static let qPlace: UInt16 = 12, wPlace: UInt16 = 13, yPlace: UInt16 = 16

    public static let leftStick: [UInt16] = [13, 0, 1, 2]
    public static let zl: UInt16 = 6, l: UInt16 = 12, r: UInt16 = 14, zr: UInt16 = 8
    public static let a: UInt16 = 38, b: UInt16 = 40, x: UInt16 = 32, y: UInt16 = 34
    public static let leftPress: UInt16 = 3, rightPress: UInt16 = 5

    /// Every key that plays, for a drawn keyboard.
    public static let all: Set<UInt16> = Set(leftStick + [zl, l, r, zr, a, b, x, y, leftPress, rightPress])

    /// The letter keys of a Mac keyboard, row by row, by place: what the small drawings show.
    public static let rows: [[UInt16]] = [
        [12, 13, 14, 15, 17, 16, 32, 34, 31, 35],
        [0, 1, 2, 3, 5, 4, 38, 40, 37, 41],
        [6, 7, 8, 9, 11, 45],
    ]

    private static let usNames: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q", 13: "W",
        14: "E", 15: "R", 16: "Y", 17: "T", 31: "O", 32: "U", 34: "I", 35: "P", 37: "L", 38: "J", 40: "K", 41: ";",
        45: "N",
    ]

    /// The key's name as printed on this Mac's keyboard, or the US name when the layout says nothing usable.
    public static func name(_ code: UInt16, typed: (UInt16) -> String?) -> String {
        if let value = typed(code)?.trimmingCharacters(in: .whitespacesAndNewlines), value.count == 1,
           value.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
            return value.uppercased()
        }
        return usNames[code] ?? "?"
    }

    public static func names(_ codes: [UInt16], typed: (UInt16) -> String?, separator: String = " ") -> String {
        codes.map { name($0, typed: typed) }.joined(separator: separator)
    }
}
