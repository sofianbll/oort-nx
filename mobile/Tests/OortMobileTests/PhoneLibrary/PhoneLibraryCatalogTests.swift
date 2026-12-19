import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import OortCore

struct PhoneLibraryCatalogTests {
    private struct Vector: Decodable, Sendable {
        struct Tree: Decodable, Sendable {
            struct Node: Decodable, Sendable {
                let id: String, name: String
                let parent: String?, type: String?, text: String?, base64: String?

                var body: Data? {
                    if let text { return Data(text.utf8) }
                    return base64.flatMap { Data(base64Encoded: $0) }
                }

                var kind: ShelfNode.Kind {
                    switch type {
                    case "folder": .folder
                    case nil, "file": .file
                    default: .other
                    }
                }
            }
            let root: String, nodes: [Node]
        }

        struct Client: Decodable {
            struct Device: Decodable {
                let platform: ShelfPlatform, system: String, architecture: String, host: Int, features: Set<String>
                var shelf: ShelfDevice { .init(platform: platform, system: system, architecture: architecture, features: features, host: host) }
            }
            let device: Device, on: Bool
        }

        struct Fault: Decodable, Sendable { let on: String, node: String }

        struct Step: Decodable {
            enum Action: String, Decodable { case list, mac, turnOff = "turn_off" }
            struct Expected: Decodable {
                struct Game: Decodable, Equatable { let title, name, version, digest, state: String }
                let error: String?, games: [Game]?, hidden: [[String]]?, problems: [[String]]?, credential: Bool?
                let name: String?, version: String?, engine: String?, bytes: Int64?, stamp: Int64?
            }
            let `do`: Action, expect: Expected, calls: Int?
            let installed: [String: String]?, order: ShelfOrder?, title: String?
        }

        let key: String, drive: Tree, faults: [Fault], client: Client, steps: [Step]
    }

    private enum BodySize: CaseIterable, Sendable { case exact, short, long, advertisedOversize }

    /// Supplies directory entries and metadata bytes from fixture values, with no server or file writes.
    private actor MemorySource: ShelfSource {
        nonisolated let root: String
        let tree: Vector.Tree
        let faults: [Vector.Fault]
        let bodySize: BodySize
        private(set) var calls = 0
        private(set) var reads: [String] = []

        init(_ fixture: Vector, bodySize: BodySize = .exact) {
            root = fixture.drive.root
            tree = fixture.drive
            faults = fixture.faults
            self.bodySize = bodySize
        }

        func children(of folder: String) async throws(ShelfError) -> [ShelfNode] {
            calls += 1
            if faults.contains(where: { $0.on == "list" && $0.node == folder }) { throw .badResponse }
            return tree.nodes.filter { $0.parent == folder }.map { node in
                let size = bodySize == .advertisedOversize && node.name.hasSuffix(".json")
                    ? ShelfMacBuild.manifestLimit + 1 : node.body.map { Int64($0.count) }
                return ShelfNode(id: node.id, name: node.name, kind: node.kind, size: size)
            }
        }

        func read(_ file: ShelfNode, range: Range<Int64>) async throws(ShelfError) -> Data {
            calls += 1
            reads.append(file.name)
            guard let node = tree.nodes.first(where: { $0.id == file.id }), let body = node.body,
                  range == 0..<Int64(body.count) else { throw .badResponse }
            switch bodySize {
            case .exact, .advertisedOversize: return body
            case .short: return body.dropLast()
            case .long: return body + Data([0])
            }
        }
    }

    private struct Hasher: ShelfHasher {
        var hash = SHA256()
        mutating func update(_ data: Data) { hash.update(data: data) }
        func hex() -> String { hash.finalize().map { String(format: "%02x", $0) }.joined() }
    }

    private static let cases = [
        "off", "turned-off", "list-ios", "list-android", "twins", "device-filter", "list-partial",
        "list-garbage", "hostile-manifests", "hostile-packages", "hostile-paths", "forged-newer",
        "mac-archive", "mac-altered", "display-name", "order", "states",
    ]

    private static func fixture(_ name: String) throws -> Vector {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let file = root.appendingPathComponent("scripts/tests/PhoneLibrary/vectors/\(name).json")
        return try JSONDecoder().decode(Vector.self, from: Data(contentsOf: file))
    }

    private static func crypto(_ fixture: Vector) throws -> ShelfCrypto {
        let der = try #require(Data(base64Encoded: fixture.key))
        let key = try P256.Signing.PublicKey(derRepresentation: der)
        return ShelfCrypto(sha256: { Hasher() }, isSigned: { message, signature in
            do {
                let seal = try P256.Signing.ECDSASignature(derRepresentation: signature)
                return key.isValidSignature(seal, for: message)
            } catch { return false }
        })
    }

    @Test(arguments: cases)
    func readsCommonVector(_ name: String) async throws {
        let fixture = try Self.fixture(name)
        let source = MemorySource(fixture)
        let credential = Mutex(fixture.client.on)
        let permissions: Set<ShelfConnector.Permission> = [.network, .readLibrary]
        let connector = ShelfConnector(id: "fixture", hosts: [], permissions: permissions,
                                       open: { source }, forget: { credential.withLock { $0 = false } })
        let connectors = ShelfConnectors([connector], choices: PhoneLibraryChoices())
        if fixture.client.on { try connectors.turnOn(connector.id, granting: permissions) }
        let crypto = try Self.crypto(fixture)

        for step in fixture.steps {
            let callsBefore = await source.calls
            var error: String?
            do {
                if step.do == .turnOff {
                    try await connectors.turnOff(connector.id)
                    #expect(credential.withLock { $0 } == step.expect.credential)
                    continue
                }
                let reader = try await connectors.source(connector.id)
                let catalog = ShelfCatalog(source: reader, crypto: crypto, retry: ShelfRetry { _ in })
                switch step.do {
                case .list:
                    let listing = try await catalog.list(for: fixture.client.device.shelf, installed: step.installed ?? [:], order: step.order ?? .name)
                    let games = listing.games.map {
                        Vector.Step.Expected.Game(title: $0.titleID, name: $0.name, version: $0.build.gameVersion,
                                                  digest: $0.build.digest, state: $0.state.rawValue)
                    }
                    #expect(games == step.expect.games)
                    #expect(listing.hidden.map { [$0.titleID, $0.name, $0.reason.rawValue] } == step.expect.hidden)
                    #expect(listing.problems.map { [$0.titleID, $0.error.code] } == step.expect.problems)
                case .mac:
                    let title = try #require(step.title)
                    let build = try #require(try await catalog.macBuild(of: title))
                    #expect(build.name == step.expect.name)
                    #expect(build.gameVersion == step.expect.version)
                    #expect(build.engineCommit == step.expect.engine)
                    #expect(build.bytes == step.expect.bytes)
                    #expect(build.stamp == step.expect.stamp)
                case .turnOff:
                    Issue.record("Turning off does not open a catalog")
                }
            } catch let failure as ShelfError { error = failure.code }
            #expect(error == step.expect.error)
            if let count = step.calls { #expect(await source.calls - callsBefore == count) }
        }
        #expect(await source.reads.allSatisfy { $0.hasSuffix(".json") || $0.hasSuffix(".sig") })
    }

    @Test func aMacArchiveIsMetadataOnlyAndOffersNoPhoneBuild() async throws {
        let fixture = try Self.fixture("mac-archive")
        let reader = MemorySource(fixture)
        let catalog = ShelfCatalog(source: reader, crypto: try Self.crypto(fixture))
        let listing = try await catalog.list(for: fixture.client.device.shelf)
        #expect(listing.games.isEmpty && listing.problems.isEmpty)
        let hidden = try #require(listing.hidden.first)
        #expect(hidden.reason == .notPrepared)
        #expect(await reader.reads.isEmpty)
        let mac = try #require(try await catalog.macBuild(of: hidden.titleID))
        #expect(mac.gameVersion == "1.2")
        #expect(await reader.reads.count > 0)
    }

    @Test(arguments: [BodySize.short, .long, .advertisedOversize])
    private func refusesMetadataOutsideItsBound(_ size: BodySize) async throws {
        let fixture = try Self.fixture("list-ios")
        let source = MemorySource(fixture, bodySize: size)
        let catalog = ShelfCatalog(source: source, crypto: try Self.crypto(fixture))
        let listing = try await catalog.list(for: fixture.client.device.shelf)
        #expect(listing.games.isEmpty)
        #expect(listing.problems.map(\.error) == [size == .advertisedOversize ? .invalidManifest : .wrongSize])
        #expect(await source.reads.count == (size == .advertisedOversize ? 0 : 1))
    }

    @Test(arguments: ["data/save/slot", "data/SAVE_device/slot", "other/romfs.img"])
    func rejectsDataOutsideTheInstallInventory(_ path: String) throws {
        // Supply exactly the metadata and verification result the checked reader would receive; no key is created.
        let title = "F10000000000CAFE", sha = String(repeating: "a", count: 64)
        let entries = [ShelfBuild.Entry(path: "Game.framework/Game", size: 1, sha256: sha),
                       ShelfBuild.Entry(path: path, size: 1, sha256: sha)]
        let digest = ShelfBuild.digest(entries, crypto: ShelfCrypto(sha256: { Hasher() }, isSigned: { _, _ in false }))
        let data = Data("""
        {"format":"oort-target","version":1,"title_id":"\(title)","game_name":"Fixture","game_version":"1","platform":"ios",
        "engine":{"commit":"\(String(sha.prefix(40)))"},"requires":{"os":"26.0","arch":"arm64","features":[],"host":1},
        "package":{"path":"Game.framework"},"unpacked_size":2,"entry_count":2,"inventory_sha256":"\(digest)",
        "entries":[{"path":"Game.framework/Game","size":1,"sha256":"\(sha)"},{"path":"\(path)","size":1,"sha256":"\(sha)"}]}
        """.utf8)
        let seal = Data([1])
        let expected = Data(ShelfBuild.signedPrefix.utf8) + data
        let crypto = ShelfCrypto(sha256: { Hasher() }, isSigned: { $0 == expected && $1 == seal })
        #expect(throws: ShelfError.unsafeName) {
            try ShelfBuild.read(data, signature: seal, stamp: 1, sha256: crypto.digest(data), titleID: title, platform: .ios, crypto: crypto)
        }
    }
}
