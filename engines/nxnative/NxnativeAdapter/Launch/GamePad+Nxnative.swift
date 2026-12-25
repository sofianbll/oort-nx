import OortLibrary

extension GamePad {
    /// What nxnative emulates (`pad_apple.h`, `dm_pad_face`; `front_mac.m`, `pad_read`). Home belongs to the engine.
    public static let nxnative = GamePad(buttons: [
        .init(.up, "↑"), .init(.down, "↓"), .init(.left, "←"), .init(.right, "→"),
        .init(.east, "A"), .init(.south, "B"), .init(.north, "X"), .init(.west, "Y"),
        .init(.leftShoulder, "L"), .init(.rightShoulder, "R"),
        .init(.leftTrigger, "ZL"), .init(.rightTrigger, "ZR"),
        .init(.leftStick, "L3"), .init(.rightStick, "R3"),
        .init(.menu, "+"), .init(.view, "−"),
    ])
}
