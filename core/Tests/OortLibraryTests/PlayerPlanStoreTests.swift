import Foundation
import XCTest
import OortLibrary

final class PlayerPlanStoreTests: XCTestCase {
    func testMissingAndPreparedPlansAreDifferentAndRoundTrip() throws {
        try withStore { url, store in
            XCTAssertNil(try store.load())
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
            var plan = PlayerPlan()
            try store.save(plan)
            XCTAssertEqual(try store.load(), plan)
            plan.mode = .inOrder
            try plan.set(.init(profileID: UUID(), controller: .init(modelKey: "synthetic")), at: 8)
            try store.save(plan)
            XCTAssertEqual(try store.load(), plan)
        }
    }

    func testUnknownFieldsSurviveEditingIncludingNestedObjectsAndLargeIntegers() throws {
        try withStore { url, store in
            let input = Data("""
                {"version":1,"mode":"merge","slots":{"1":{
                  "profileID":"8EF3099F-EA86-4EE4-B0FB-BB1FA345C3E8","futureSlot":null,
                  "controller":{"id":"C9C0B20E-01AC-4FBA-AF69-EF1FAA743228","modelKey":"pad",
                                "futureController":{"sequence":18446744073709551615}}}},
                 "futureRoot":[1,"x",false]}
                """.utf8)
            try input.write(to: url)
            var plan = try XCTUnwrap(store.load())
            var slot = try XCTUnwrap(plan.slot(1))
            slot.profileID = nil
            try plan.set(slot, at: 1)
            plan.mode = .inOrder
            try store.save(plan)
            let previous = try JSONDecoder().decode(CatalogJSON.self, from: input)
            let result = try JSONDecoder().decode(CatalogJSON.self, from: Data(contentsOf: url))
            XCTAssertEqual(result["futureRoot"], previous["futureRoot"])
            XCTAssertEqual(result["slots"]?["1"]?["futureSlot"], .null)
            XCTAssertNil(result["slots"]?["1"]?["profileID"])
            XCTAssertEqual(result["slots"]?["1"]?["controller"]?["futureController"],
                           previous["slots"]?["1"]?["controller"]?["futureController"])

            slot.controller = .init(modelKey: "replacement")
            try plan.set(slot, at: 1)
            try store.save(plan)
            let replaced = try JSONDecoder().decode(CatalogJSON.self, from: Data(contentsOf: url))
            XCTAssertNil(replaced["slots"]?["1"]?["controller"]?["futureController"])
        }
    }

    /// The three files 0.6.3 wrote, one per mode of its Players screen, then « all on player 3 ».
    func testThePlansOf063ReloadWithTheirPlayers() throws {
        let alex = "8EF3099F-EA86-4EE4-B0FB-BB1FA345C3E8", camille = "5C7B1E52-6C0D-4F0B-9C38-0C5E0E1D7A11"
        func file(_ mode: String) -> Data {
            Data("""
                {"mode":\(mode),"slots":{
                  "1":{"controller":{"id":"C9C0B20E-01AC-4FBA-AF69-EF1FAA743228","modelKey":"pro controller","stableID":"hid:a"},"profileID":"\(alex)"},
                  "2":{"controller":{"id":"0D2A6F5B-7C1E-4B7A-8E55-3B1E0C9A4F10","modelKey":"xbox","stableID":"hid:b"},"profileID":"\(camille)"}},
                 "version":1}
                """.utf8)
        }
        let pads = ["b", "a"].map { ConnectedPlayerController(id: $0, stableID: "hid:\($0)") }
        for (mode, on) in [("\"inOrder\"", false), ("\"pressToJoin\"", false), ("\"merge\"", true), ("\"merge\",\"mergePlayer\":3", true)] {
            try withStore { url, store in
                let bytes = file(mode)
                try bytes.write(to: url)
                let plan = try XCTUnwrap(store.load(), mode)
                XCTAssertEqual(try JSONDecoder().decode(PlayerPlan.self, from: bytes), plan, "The settings keep a plan too")
                XCTAssertEqual(plan.everyControllerIsPlayerOne, on, mode)
                XCTAssertEqual(plan.slot(1)?.profileID?.uuidString, alex, mode)
                XCTAssertEqual(plan.slot(1)?.controller?.stableID, "hid:a", mode)
                XCTAssertEqual(plan.slot(2)?.profileID?.uuidString, camille, mode)
                XCTAssertEqual(plan.slot(2)?.controller?.stableID, "hid:b", mode)
                XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: plan), on ? ["a": 1, "b": 1] : ["a": 1, "b": 2], mode)
                XCTAssertEqual(try Data(contentsOf: url), bytes, "Reading rewrites nothing")
            }
        }
    }

    func testAllOnPlayerThreeStaysInTheFileUntilTheSwitchIsTurned() throws {
        try withStore { url, store in
            try Data(#"{"version":1,"mode":"merge","mergePlayer":3,"slots":{"3":{}}}"#.utf8).write(to: url)
            func target() throws -> CatalogJSON? {
                try JSONDecoder().decode(CatalogJSON.self, from: Data(contentsOf: url))["mergePlayer"]
            }
            var plan = try XCTUnwrap(store.load())
            try plan.set(.init(profileID: UUID()), at: 2)
            try store.save(plan)
            XCTAssertEqual(try target(), .number(3), "Another player's change leaves it")
            let off = try XCTUnwrap(PlayerPlan.everyControllerIsPlayerOne(false, in: plan))
            try store.save(off)
            XCTAssertNil(try target())
            try store.save(XCTUnwrap(PlayerPlan.everyControllerIsPlayerOne(true, in: off)))
            XCTAssertNil(try target())
            XCTAssertEqual(try store.load()?.everyControllerIsPlayerOne, true)
        }
    }

    func testMalformedUnknownVersionAndInvalidSlotsNeverGetOverwritten() throws {
        try withStore { url, store in
            for text in ["{", #"{"version":2,"mode":"merge","slots":{}}"#,
                         #"{"version":1,"mode":"unknown","slots":{}}"#,
                         #"{"version":1,"mode":"inOrder","slots":{"9":{}}}"#,
                         #"{"version":1,"mode":"merge","mergePlayer":9,"slots":{}}"#,
                         #"{"version":1,"mode":"inOrder","slots":{"1":{"profileID":"broken"}}}"#] {
                let bytes = Data(text.utf8)
                try bytes.write(to: url)
                XCTAssertThrowsError(try store.load(), text)
                XCTAssertThrowsError(try store.save(PlayerPlan()), text)
                XCTAssertEqual(try Data(contentsOf: url), bytes)
            }
        }
    }

    func testABrokenSymlinkIsNotAnAbsentPlan() throws {
        try withStore { url, store in
            let target = url.deletingLastPathComponent().appendingPathComponent("missing.json")
            try FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
            let link = try FileManager.default.destinationOfSymbolicLink(atPath: url.path)
            XCTAssertThrowsError(try store.load())
            XCTAssertThrowsError(try store.save(PlayerPlan()))
            XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: url.path), link)
            XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        }
    }

    private func withStore(_ body: (URL, PlayerPlanStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("players.json")
        try body(url, PlayerPlanStore(url: url))
    }
}
