import XCTest
import OortLibrary
@testable import OortMac

final class SteamManifestWatcherTests: XCTestCase {
    @MainActor
    func testStoppingBeforeTheScanEndsDoesNotReopenTheStream() async throws {
        let fixture = try WatchedSteamFolders.temporary(in: self)
        let library = try fixture.library()
        let scanner = DispatchSemaphore(value: 0)
        let started = expectation(description: "Source is still scanning")
        let source = try fixture.source(at: library) { root, cancelled in
            started.fulfill()
            _ = scanner.wait(timeout: .now() + 30)
            return try SteamLibrarySource(root: root).scan(cancelled: cancelled)
        }
        var watcher: SteamManifestWatcher? = SteamManifestWatcher()
        weak var retained = watcher
        watcher?.follow(source)
        source.refresh()
        await fulfillment(of: [started], timeout: 30)
        watcher?.stop()
        scanner.signal()
        await source.settled()
        XCTAssertFalse(source.libraryRoots.isEmpty, "The late scan must really publish roots")
        watcher = nil
        XCTAssertNil(retained, "A late scan reopened the stream after stop")
        retained?.stop()
    }

    @MainActor
    func testFollowingContinuesAcrossEmptyAndReturningRoots() async throws {
        let fixture = try WatchedSteamFolders.temporary(in: self)
        let library = try fixture.library()
        let source = try fixture.source(at: library) { root, cancelled in
            try SteamLibrarySource(root: root).scan(cancelled: cancelled)
        }
        let changed = expectation(description: "Returning source is watched")
        let watcher = SteamManifestWatcher { changed.fulfill() }
        defer { watcher.stop() }
        watcher.follow(source)
        source.refresh()
        await source.settled()
        source.configure(enabled: false, root: library)
        XCTAssertTrue(source.libraryRoots.isEmpty)
        source.configure(enabled: true, root: library)
        await source.settled()
        XCTAssertFalse(source.libraryRoots.isEmpty)
        try fixture.manifest(in: library)
        await fulfillment(of: [changed], timeout: 30)
    }

    @MainActor
    func testRetriesTheSameLibraryWhenItsFolderBecomesAvailable() async throws {
        let f = try WatchedSteamFolders.temporary(in: self)
        let library = f.root.appendingPathComponent("Later")
        let changed = expectation(description: "Newly available library is watched")
        let watcher = SteamManifestWatcher { changed.fulfill() }
        defer { watcher.stop() }
        watcher.watch([library], root: library)
        _ = try f.library("Later")
        watcher.watch([library], root: library)
        try f.manifest(in: library)
        await fulfillment(of: [changed], timeout: 30)
    }

    @MainActor
    func testAddsANewlyAvailableLibraryAlongsideAnExistingStream() async throws {
        let f = try WatchedSteamFolders.temporary(in: self)
        let root = try f.library()
        let library = f.root.appendingPathComponent("Later")
        let changed = expectation(description: "Additional library is watched")
        let watcher = SteamManifestWatcher { changed.fulfill() }
        defer { watcher.stop() }
        watcher.watch([root, library], root: root)
        _ = try f.library("Later")
        watcher.watch([root, library], root: root)
        try f.manifest(in: library)
        await fulfillment(of: [changed], timeout: 30)
    }

    @MainActor
    func testTheStreamKeepsItsWatcherAliveUntilStopped() throws {
        let f = try WatchedSteamFolders.temporary(in: self)
        let library = try f.library()
        weak var weakWatcher: SteamManifestWatcher?
        do {
            let watcher = SteamManifestWatcher()
            watcher.watch([library], root: library)
            weakWatcher = watcher
        }
        // A callback already queued must still find its watcher.
        XCTAssertNotNil(weakWatcher)
        weakWatcher?.stop()
        // The stream lets go of its context on its queue (the main one).
        let deadline = Date().addingTimeInterval(30)
        while weakWatcher != nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertNil(weakWatcher, "The stream never released its watcher after stop")
    }
}

/// Steam folders the watcher can see: a library's `steamapps` and one manifest; nothing else is read.
private struct WatchedSteamFolders {
    let root: URL

    static func temporary(in test: XCTestCase) throws -> Self {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("SteamWatcherTests-" + UUID().uuidString)
            .resolvingSymlinksInPath().standardizedFileURL
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        test.addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return Self(root: root)
    }

    func library(_ relative: String = "Steam") throws -> URL {
        let library = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: library.appendingPathComponent("steamapps/common"), withIntermediateDirectories: true)
        return library
    }

    @MainActor
    func source(at library: URL, scanner: @escaping CatalogSourcesModel.Scanner) throws -> CatalogSourcesModel {
        let store = CatalogStore(directory: root.appendingPathComponent("Catalog"), kinds: .base, legacy: nil)
        let repository = CatalogRepository(store: store)
        let configuration = try XCTUnwrap(try repository.configureSource(.steam, enabled: true, root: library).source(.steam))
        return CatalogSourcesModel(repository: repository, initialConfiguration: configuration, scanner: scanner) { _ in }
    }

    func manifest(in library: URL) throws {
        let text = "\"AppState\" { \"appid\" \"10\" \"name\" \"First game\" \"installdir\" \"First\" }"
        try Data(text.utf8).write(to: library.appendingPathComponent("steamapps/appmanifest_10.acf"))
    }
}
