import Testing
@testable import OortCore

struct PhoneLibraryNameTests {
    // Path-only cases from the shared hostile-paths vector; no account or payload is needed.
    @Test(arguments: [
        "../outside", "Game.framework/../../x", "/absolute", "a\\b", "c:d",
        "prod.keys", "data/TITLE.KEYS", "save/user", "Save_1/slot", ".hidden", "a/.b",
        "x.rclonelink", "line\nbreak", "left\u{202E}right", "dot.", "space ", "data/save/slot", "Data/SAVE_device/slot",
        "a//b", "", "a/./b", String(repeating: "n", count: 300), Array(repeating: "d", count: 20).joined(separator: "/"),
    ])
    func refusesUnsafeEntry(_ path: String) {
        #expect(!ShelfNames.isSafePath(path))
    }

    @Test(arguments: ["a", "Game.framework/Info.plist", "data/romfs.img", "é/日本.bin", "a b/c"])
    func acceptsPlainRelativeEntry(_ path: String) {
        #expect(ShelfNames.isSafePath(path))
    }

    @Test func requiresOneExactChildOfTheExpectedKind() throws {
        let exact = ShelfNode(id: "a", name: "Café", kind: .folder)
        let caseAlias = ShelfNode(id: "b", name: "CAFÉ", kind: .folder)
        let unicodeAlias = ShelfNode(id: "c", name: "Cafe\u{301}", kind: .folder)
        let shortcut = ShelfNode(id: "d", name: exact.name, kind: .other)

        #expect(try ShelfNode.only(exact.name, kind: .folder, in: [exact]) == exact)
        #expect(try ShelfNode.only(exact.name, kind: .folder, in: []) == nil)
        for alias in [caseAlias, unicodeAlias] {
            #expect(throws: ShelfError.ambiguous) { try ShelfNode.only(exact.name, kind: .folder, in: [alias]) }
            #expect(throws: ShelfError.ambiguous) { try ShelfNode.only(exact.name, kind: .folder, in: [exact, alias]) }
        }
        #expect(throws: ShelfError.ambiguous) { try ShelfNode.only(exact.name, kind: .folder, in: [shortcut]) }
    }
}
