import Foundation
import Synchronization
import XCTest
@testable import OortLibrary

/// A Steam image already on disk is told from damaged bytes by its header: nothing is decoded or encoded again.
final class SteamImageCacheTests: XCTestCase {
    func testAHundredRequestsForACachedImageEncodeNothing() async throws {
        try await withService { service, network, resizer in
            let downloaded = await service.image(appID: 10, slot: .cover)
            let file = try XCTUnwrap(downloaded)
            XCTAssertEqual(resizer.count, 1, "the download is resized once")
            for _ in 0..<100 {
                let again = await service.image(appID: 10, slot: .cover)
                XCTAssertEqual(again, file)
            }
            XCTAssertEqual(resizer.count - 1, 0, "encodings for 100 requests of a cached image")
            XCTAssertEqual(network.count, 1)
        }
    }

    func testAnOldImageIsAskedAgainAndKeptWhileOffline() async throws {
        try await withService { service, network, _ in
            let downloaded = await service.image(appID: 10, slot: .cover)
            let file = try XCTUnwrap(downloaded)
            let old = Date(timeIntervalSinceNow: -8 * 86_400)
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: file.path)
            network.goOffline()
            let kept = await service.image(appID: 10, slot: .cover)
            XCTAssertEqual(kept, file)
            XCTAssertGreaterThan(network.count, 1, "after a week Steam is asked again")
        }
    }

    func testDamagedCachedBytesAreDownloadedAgain() async throws {
        try await withService { service, network, _ in
            let downloaded = await service.image(appID: 10, slot: .cover)
            let file = try XCTUnwrap(downloaded)
            let sound = try Data(contentsOf: file)
            try Data("damaged".utf8).write(to: file)
            let repaired = await service.image(appID: 10, slot: .cover)
            XCTAssertEqual(repaired, file)
            XCTAssertEqual(try Data(contentsOf: file), sound)
            XCTAssertEqual(network.count, 2)
        }
    }

    private func withService(_ body: (SteamMetadataService, Network, CountingResizer) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("steam-images-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) } // ignored: only the disposable fixture is removed
        let network = Network(), resizer = CountingResizer()
        let service = SteamMetadataService(directory: folder, transport: { _ in try network.image() })
        try await PlatformServices.$scoped.withValue(.init(imageResizer: resizer)) {
            try await body(service, network, resizer)
        }
    }
}

/// Steam's image server: one cover, or no network at all.
private final class Network: Sendable {
    private let state = Mutex((count: 0, offline: false))
    var count: Int { state.withLock { $0.count } }
    func goOffline() { state.withLock { $0.offline = true } }
    func image() throws -> Data {
        let offline = state.withLock { state in
            state.count += 1
            return state.offline
        }
        if offline { throw URLError(.notConnectedToInternet) }
        return TestImages.png(width: 600, height: 900)
    }
}

private final class CountingResizer: ImageResizer {
    private let calls = Mutex(0)
    var count: Int { calls.withLock { $0 } }
    func resized(_ data: Data, maxPixelSize: CGFloat, png: Bool) -> Data? {
        calls.withLock { $0 += 1 }
        return FakeImageResizer().resized(data, maxPixelSize: maxPixelSize, png: png)
    }
}
