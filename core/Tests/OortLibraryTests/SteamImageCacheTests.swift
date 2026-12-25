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

    func testAHundredRequestsForACachedAchievementIconEncodeNothing() async throws {
        try await withService { service, network, resizer in
            let downloaded = await service.achievementIcon(appID: 10, file: "ab.jpg")
            let file = try XCTUnwrap(downloaded)
            XCTAssertEqual(resizer.count, 1, "the download is checked once")
            for _ in 0..<100 {
                let again = await service.achievementIcon(appID: 10, file: "ab.jpg")
                XCTAssertEqual(again, file)
            }
            XCTAssertEqual(resizer.count - 1, 0, "encodings for 100 requests of a cached icon")
            XCTAssertEqual(network.count, 1)
        }
    }

    func testADamagedCachedIconIsDownloadedAgain() async throws {
        try await withService { service, network, _ in
            let downloaded = await service.achievementIcon(appID: 10, file: "ab.jpg")
            let file = try XCTUnwrap(downloaded)
            let sound = try Data(contentsOf: file)
            try Data("damaged".utf8).write(to: file)
            let repaired = await service.achievementIcon(appID: 10, file: "ab.jpg")
            XCTAssertEqual(repaired, file)
            XCTAssertEqual(try Data(contentsOf: file), sound)
            XCTAssertEqual(network.count, 2)
        }
    }

    /// An icon is kept as Steam sent it: one the system decodes and `ImageHeader` does not know stays, even offline.
    func testACachedIconOfAnotherKindIsKeptWhileOffline() async throws {
        let bitmap = Data("BM, an image only the system reads".utf8)
        XCTAssertNil(ImageHeader.pixelSize(of: bitmap))
        try await withService(resizer: CountingResizer(alsoReads: bitmap)) { service, network, _ in
            network.serve(bitmap)
            let downloaded = await service.achievementIcon(appID: 10, file: "ab.jpg")
            let file = try XCTUnwrap(downloaded)
            network.goOffline()
            let kept = await service.achievementIcon(appID: 10, file: "ab.jpg")
            XCTAssertEqual(kept, file)
            XCTAssertEqual(network.count, 1)
        }
    }

    private func withService(resizer: CountingResizer = CountingResizer(),
                             _ body: (SteamMetadataService, Network, CountingResizer) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("steam-images-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) } // ignored: only the disposable fixture is removed
        let network = Network()
        let service = SteamMetadataService(directory: folder, transport: { _ in try network.image() })
        try await PlatformServices.$scoped.withValue(.init(imageResizer: resizer)) {
            try await body(service, network, resizer)
        }
    }
}

/// Steam's image server: one image, or no network at all.
private final class Network: Sendable {
    private let state = Mutex((count: 0, offline: false, image: TestImages.png(width: 600, height: 900)))
    var count: Int { state.withLock { $0.count } }
    func goOffline() { state.withLock { $0.offline = true } }
    func serve(_ image: Data) { state.withLock { $0.image = image } }
    func image() throws -> Data {
        let (offline, image) = state.withLock { state in
            state.count += 1
            return (state.offline, state.image)
        }
        if offline { throw URLError(.notConnectedToInternet) }
        return image
    }
}

private final class CountingResizer: ImageResizer {
    private let calls = Mutex(0)
    /// Bytes the system would decode and `ImageHeader` refuses.
    private let extra: Data?
    init(alsoReads extra: Data? = nil) { self.extra = extra }
    var count: Int { calls.withLock { $0 } }
    func resized(_ data: Data, maxPixelSize: CGFloat, png: Bool) -> Data? {
        calls.withLock { $0 += 1 }
        if data == extra { return data }
        return FakeImageResizer().resized(data, maxPixelSize: maxPixelSize, png: png)
    }
}
