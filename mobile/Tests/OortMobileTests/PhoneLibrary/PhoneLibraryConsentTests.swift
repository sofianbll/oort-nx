import Foundation
import OortCore
import Synchronization
import Testing

final class PhoneLibraryChoices: ShelfChoices {
    private let values = Mutex<[String: Set<String>]>([:])

    func permissions(of connector: String) -> Set<String>? { values.withLock { $0[connector] } }
    func set(_ permissions: Set<String>?, of connector: String) { values.withLock { $0[connector] = permissions } }
}

struct PhoneLibraryConsentTests {
    private struct EmptySource: ShelfSource {
        let root = "test-root"
        func children(of folder: String) async throws(ShelfError) -> [ShelfNode] { [] }
        func read(_ file: ShelfNode, range: Range<Int64>) async throws(ShelfError) -> Data { throw .notFound }
    }

    @Test func aSourceRequiresConsentAndRequestsItAgainForMorePermissions() async throws {
        let choices = PhoneLibraryChoices()
        let opened = Mutex(0)
        let forgotten = Mutex(0)
        let id = "test"
        let required: Set<ShelfConnector.Permission> = [.network, .readLibrary]
        let source = ShelfConnector(id: id, hosts: [], permissions: required, open: {
            opened.withLock { $0 += 1 }
            return EmptySource()
        }, forget: {
            forgotten.withLock { $0 += 1 }
        })
        let connectors = ShelfConnectors([source], choices: choices)
        #expect(!connectors.isOn(id))
        await #expect(throws: ShelfError.sourceOff) { try await connectors.source(id) }
        #expect(throws: ShelfError.sourceOff) { try connectors.turnOn(id, granting: [.network]) }
        #expect(throws: ShelfError.sourceOff) { try connectors.turnOn("missing", granting: required) }
        #expect(opened.withLock { $0 } == 0)

        try connectors.turnOn(id, granting: required.union([.storeBuilds]))
        let active = try await connectors.source(id)
        #expect(active.root == "test-root")
        #expect(opened.withLock { $0 } == 1)

        let wider = ShelfConnector(id: id, hosts: [], permissions: required.union([.storeBuilds]), open: { EmptySource() }, forget: {})
        let updated = ShelfConnectors([wider], choices: choices)
        #expect(!updated.isOn(id))
        await #expect(throws: ShelfError.sourceOff) { try await updated.source(id) }
        #expect(!ShelfConnectors([], choices: choices).isOn(id))

        try await connectors.turnOff(id)
        #expect(forgotten.withLock { $0 } == 1)
        #expect(!connectors.isOn(id))
        #expect(opened.withLock { $0 } == 1)
    }

    @Test func aFailureToForgetDoesNotLeaveTheSourceOn() async throws {
        let id = "test"
        let source = ShelfConnector(id: id, hosts: [], permissions: [.readLibrary], open: { EmptySource() },
                                    forget: { () async throws(ShelfError) in throw .localFile })
        let connectors = ShelfConnectors([source], choices: PhoneLibraryChoices())
        try connectors.turnOn(id, granting: [.readLibrary])
        await #expect(throws: ShelfError.localFile) { try await connectors.turnOff(id) }
        #expect(!connectors.isOn(id))
        await #expect(throws: ShelfError.sourceOff) { try await connectors.source(id) }
    }

    @Test func aResultThatArrivesAfterConsentWasRemovedIsNotReturned() async throws {
        let id = "test"
        let choices = PhoneLibraryChoices()
        let source = ShelfConnector(id: id, hosts: [], permissions: [.readLibrary], open: {
            choices.set(nil, of: id)
            return EmptySource()
        }, forget: {})
        let connectors = ShelfConnectors([source], choices: choices)
        try connectors.turnOn(id, granting: [.readLibrary])
        await #expect(throws: ShelfError.sourceOff) { try await connectors.source(id) }
    }

    @Test func retriesTemporaryFailuresButDoesNotRepeatRefusals() async throws {
        let waits = Mutex<[Int]>([])
        let retry = ShelfRetry { seconds in waits.withLock { $0.append(seconds) } }
        await #expect(throws: ShelfError.server) { try await retry.run { () throws(ShelfError) in throw .server } }
        #expect(waits.withLock { $0 } == [1, 2, 4])
        await #expect(throws: ShelfError.accessDenied) { try await retry.run { () throws(ShelfError) in throw .accessDenied } }
        await #expect(throws: ShelfError.busy(retryAfter: 61)) {
            try await retry.run { () throws(ShelfError) in throw .busy(retryAfter: 61) }
        }
        #expect(waits.withLock { $0 } == [1, 2, 4])
    }
}
