import Crypto
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import OortLibrary

final class RcloneDownloadTests: XCTestCase {
    private final class FixtureTransport: URLProtocol {
        struct Reply {
            let status: Int
            let body: Data
            let declaredLength: Int?
            let splitAt: Int?
            let stopped: XCTestExpectation?
        }

        static let responses = NSLock()
        static var fixtures: [String: Reply] = [:]

        private var reply: Reply? {
            guard let path = request.url?.path else { return nil }
            return Self.responses.withLock { Self.fixtures[path] }
        }

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            guard let url = request.url, let reply else {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
                return
            }
            // CFNetwork must deliver the headers without waiting to sniff archive bytes.
            var headers = ["Content-Type": "application/zip", "X-Content-Type-Options": "nosniff"]
            if let length = reply.declaredLength { headers["Content-Length"] = String(length) }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: reply.status,
                httpVersion: "HTTP/1.1", headerFields: headers)!, cacheStoragePolicy: .notAllowed)
            if let split = reply.splitAt {
                client?.urlProtocol(self, didLoad: reply.body.prefix(split))
                client?.urlProtocol(self, didLoad: reply.body.dropFirst(split))
            } else if !reply.body.isEmpty {
                client?.urlProtocol(self, didLoad: reply.body)
            }
            // No EOF when a test is waiting for cancellation.
            if reply.stopped == nil { client?.urlProtocolDidFinishLoading(self) }
        }
        override func stopLoading() { reply?.stopped?.fulfill() }
    }

    private struct Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rclone-test-\(UUID())", isDirectory: true)
        var installer: RcloneDownload { installer(acceptingSignature: true) }
        func installer(acceptingSignature: Bool) -> RcloneDownload {
            let bytes = try! Data(contentsOf: URL(fileURLWithPath: "/usr/bin/true"))
            return .init(supportRoot: root.appendingPathComponent("Support", isDirectory: true),
                         expectedSHA256: SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(),
                         verifier: FixtureSignature(signed: acceptingSignature ? bytes : Data()))
        }
        var transport: URLSessionConfiguration {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [FixtureTransport.self]
            return configuration
        }
        func release(_ body: Data?, size: Int? = nil, badHash: Bool = false,
                     status: Int = 200, executableBytes: Int = 1, declaredLength: Int? = nil,
                     splitAt: Int? = nil, stopped: XCTestExpectation? = nil) -> RcloneDownload.Release {
            let url = URL(string: "https://\(RcloneDownload.host)/fixture/\(UUID())")!
            if let body {
                let reply = FixtureTransport.Reply(status: status, body: body, declaredLength: declaredLength,
                                                   splitAt: splitAt, stopped: stopped)
                FixtureTransport.responses.withLock { FixtureTransport.fixtures[url.path] = reply }
            }
            return .init(url: url, bytes: size ?? body?.count ?? 1,
                         sha256: badHash ? "" : SHA256.hash(data: body ?? Data()).map { String(format: "%02x", $0) }.joined(),
                         member: "fixture", executableBytes: executableBytes)
        }
        func dispose(_ release: RcloneDownload.Release) {
            _ = FixtureTransport.responses.withLock { FixtureTransport.fixtures.removeValue(forKey: release.url.path) }
        }
        func clean() { try? FileManager.default.removeItem(at: root) }
        func nothingInstalled() {
            XCTAssertNil(installer.installedExecutable)
            let parent = installer.directory.deletingLastPathComponent()
            XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? [], [])
        }
    }

    func testRefusesWrongHashTruncationOversizeRedirectAndOffline() async {
        let fixture = Fixture()
        defer { fixture.clean() }
        let bytes = Data([1, 2, 3])
        let cases: [(RcloneDownload.Release, RcloneDownload.Failure)] = [
            (fixture.release(bytes, badHash: true), .integrity),
            (fixture.release(bytes, size: 4), .response),
            (fixture.release(bytes, size: 2), .response),
            (fixture.release(Data(), status: 302), .redirect),
            (fixture.release(nil), .network),
        ]
        for (release, expected) in cases {
            defer { fixture.dispose(release) }
            do {
                _ = try await fixture.installer.install(release, transport: fixture.transport)
                XCTFail("Accepted a refused download: \(expected)")
            } catch { XCTAssertEqual(error as? RcloneDownload.Failure, expected) }
            fixture.nothingInstalled()
        }
    }

    func testRedirectDelegateRejectsOtherOriginsWithoutFollowingThem() {
        let origin = RcloneDownload.release.url
        let policy = RcloneDownload.RedirectPolicy(origin: origin)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: origin)
        let response = HTTPURLResponse(url: origin, statusCode: 302, httpVersion: nil, headerFields: nil)!
        for target in [origin, URL(string: "https://elsewhere.invalid/tool")!,
                       URL(string: "http://\(RcloneDownload.host)/tool")!,
                       URL(string: "https://\(RcloneDownload.host):8443/tool")!] {
            let result = expectation(description: "Redirect decision")
            policy.urlSession(session, task: task, willPerformHTTPRedirection: response,
                              newRequest: URLRequest(url: target)) { request in
                XCTAssertEqual(request?.url, target == origin ? origin : nil)
                result.fulfill()
            }
            wait(for: [result], timeout: 1)
        }
    }

    func testNoSpaceStopsBeforeNetworkAndWriteErrorsAreNormalized() async {
        let fixture = Fixture()
        defer { fixture.clean() }
        let release = fixture.release(nil)
        for capacity: (URL) throws -> Int? in [{ _ in 0 }, { _ in throw POSIXError(.ENOSPC) }] {
            do {
                _ = try await fixture.installer.install(release, transport: fixture.transport, available: capacity)
                XCTFail("Installed without space")
            } catch { XCTAssertEqual(error as? RcloneDownload.Failure, .space) }
            fixture.nothingInstalled()
        }
    }

    func testCancellationBeforeCommitLeavesNothingInstalled() async {
        let fixture = Fixture()
        defer { fixture.clean() }
        let stopped = expectation(description: "Transport cancelled before EOF")
        let release = fixture.release(Data(repeating: 42, count: 1024 * 1024), size: 2 * 1024 * 1024, stopped: stopped)
        defer { fixture.dispose(release) }
        let downloading = expectation(description: "Received response bytes")
        let task = Task {
            try await fixture.installer.install(release, transport: fixture.transport, progress: { fraction in
                XCTAssertEqual(fraction, 0.5)
                let files = FileManager.default
                let parent = fixture.installer.directory.deletingLastPathComponent()
                let stages = (try? files.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)) ?? []
                XCTAssertEqual(stages.count, 1)
                for stage in stages {
                    XCTAssertFalse(files.fileExists(atPath: stage.appendingPathComponent("download.zip").path),
                                   "The verified archive name appeared before the SHA-256 check")
                    XCTAssertFalse(files.fileExists(atPath: stage.appendingPathComponent("payload").path))
                }
                downloading.fulfill()
            })
        }
        await fulfillment(of: [downloading], timeout: 8)
        task.cancel()
        do { _ = try await task.value; XCTFail("Published after cancellation") }
        catch { XCTAssertTrue(error is CancellationError) }
        await fulfillment(of: [stopped], timeout: 2)
        fixture.nothingInstalled()
    }

    func testOversizedHeaderIsCancelledWithoutAnyBodyOrEOF() async {
        await assertOversizedResponseIsCancelled(body: Data(), declaredLength: 2 * 1024 * 1024)
    }

    func testOversizedBodyIsCancelledWithoutAnyLengthHeaderOrEOF() async {
        let limit = 1024 * 1024
        await assertOversizedResponseIsCancelled(body: Data(repeating: 42, count: 2 * limit), splitAt: limit)
    }

    private func assertOversizedResponseIsCancelled(body: Data, declaredLength: Int? = nil, splitAt: Int? = nil) async {
        let fixture = Fixture()
        defer { fixture.clean() }
        let stopped = expectation(description: "Transport stopped before EOF")
        let refused = expectation(description: "Oversized archive refused")
        let release = fixture.release(body, size: 1024 * 1024, declaredLength: declaredLength,
                                      splitAt: splitAt, stopped: stopped)
        defer { fixture.dispose(release) }
        let task = Task {
            do {
                _ = try await fixture.installer.install(release, transport: fixture.transport)
                XCTFail("Accepted an oversized archive")
            } catch { XCTAssertEqual(error as? RcloneDownload.Failure, .response) }
            refused.fulfill()
        }
        await fulfillment(of: [stopped, refused], timeout: 3)
        task.cancel()
        await task.value
        fixture.nothingInstalled()
    }

    func testVerifiedArchiveIsPublishedOnlyWithSignedMember() async throws {
        let fixture = Fixture()
        defer { fixture.clean() }
        let files = FileManager.default
        try files.createDirectory(at: fixture.root, withIntermediateDirectories: false)
        let member = fixture.root.appendingPathComponent("fixture")
        let archive = fixture.root.appendingPathComponent("fixture.zip")
        func zip() throws -> Data {
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            zip.arguments = ["-qj", archive.path, member.path]
            try zip.run()
            zip.waitUntilExit()
            XCTAssertEqual(zip.terminationStatus, 0)
            let data = try Data(contentsOf: archive)
            try files.removeItem(at: archive)
            return data
        }
        try files.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: member)
        let bytes = try Data(contentsOf: member)
        let zipBytes = try zip()
        let badArchive = fixture.release(zipBytes, badHash: true, executableBytes: bytes.count)
        defer { fixture.dispose(badArchive) }
        do {
            _ = try await fixture.installer.install(badArchive, transport: fixture.transport)
            XCTFail("A signed member cannot bypass the ZIP digest")
        } catch { XCTAssertEqual(error as? RcloneDownload.Failure, .integrity) }
        fixture.nothingInstalled()
        let signed = fixture.release(zipBytes, executableBytes: bytes.count)
        defer { fixture.dispose(signed) }
        do {
            _ = try await fixture.installer(acceptingSignature: false).install(signed, transport: fixture.transport)
            XCTFail("Published a verified digest with a refused signature")
        } catch { XCTAssertEqual(error as? RcloneDownload.Failure, .integrity) }
        fixture.nothingInstalled()
        let installed = try await fixture.installer.install(signed, transport: fixture.transport)
        XCTAssertEqual(fixture.installer.installedExecutable, installed)
        XCTAssertEqual(try Data(contentsOf: installed), try Data(contentsOf: member))
        let extras = try files.contentsOfDirectory(atPath: fixture.installer.directory.deletingLastPathComponent().path)
        XCTAssertEqual(extras, [fixture.installer.directory.lastPathComponent])
        try Data().write(to: fixture.installer.directory.appendingPathComponent("rclone.conf"))
        XCTAssertNil(fixture.installer.installedExecutable)
        XCTAssertThrowsError(try fixture.installer.moveInstalledCopyToTrash())
    }

    func testRemovalDoesNotTouchUnownedOrSymlinkedCopy() throws {
        let fixture = Fixture()
        defer { fixture.clean() }
        let files = FileManager.default
        try files.createDirectory(at: fixture.installer.directory, withIntermediateDirectories: true)
        let candidate = fixture.installer.directory.appendingPathComponent("rclone")
        try files.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: candidate)
        XCTAssertNil(fixture.installer.installedExecutable)
        XCTAssertThrowsError(try fixture.installer.moveInstalledCopyToTrash())
        XCTAssertTrue(files.fileExists(atPath: candidate.path))

        let parent = fixture.installer.directory.deletingLastPathComponent()
        let elsewhere = fixture.root.appendingPathComponent("external", isDirectory: true)
        try files.moveItem(at: parent, to: elsewhere)
        try files.createSymbolicLink(at: parent, withDestinationURL: elsewhere)
        XCTAssertNil(fixture.installer.installedExecutable)
        XCTAssertThrowsError(try fixture.installer.moveInstalledCopyToTrash())
        XCTAssertTrue(files.fileExists(atPath: candidate.path))
    }

    func testReceiptDoesNotMakeAnUnsignedExecutableAvailable() throws {
        let fixture = Fixture()
        defer { fixture.clean() }
        let files = FileManager.default
        try files.createDirectory(at: fixture.installer.directory, withIntermediateDirectories: true)
        let candidate = fixture.installer.directory.appendingPathComponent("rclone")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: candidate)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: candidate.path)
        try Data().write(to: fixture.installer.directory.appendingPathComponent("oort-install"))
        XCTAssertNil(fixture.installer.installedExecutable)
    }

    func testManagedReceiptCannotAuthorizeADifferentSignedExecutable() throws {
        let fixture = Fixture()
        defer { fixture.clean() }
        let tool = fixture.installer
        let files = FileManager.default
        try files.createDirectory(at: tool.directory, withIntermediateDirectories: true)
        let candidate = tool.directory.appendingPathComponent("rclone")
        try files.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: candidate)
        try Data().write(to: tool.directory.appendingPathComponent("oort-install"))
        XCTAssertEqual(tool.installedExecutable, candidate)
        let launch = try tool.launchable()
        try files.removeItem(at: candidate)
        try files.copyItem(at: URL(fileURLWithPath: "/usr/bin/false"), to: candidate)
        XCTAssertNil(tool.installedExecutable, "A different signed file passed the managed resolver")
        XCTAssertThrowsError(try tool.launchable())
        XCTAssertEqual(try Data(contentsOf: launch.url), try Data(contentsOf: URL(fileURLWithPath: "/usr/bin/true")))
        XCTAssertEqual(try RcloneDownload.launchable(URL(fileURLWithPath: "/usr/bin/false")).url.path, "/usr/bin/false")
    }

    func testConcurrentInstallersBothReturnTheVerifiedCopy() async throws {
        actor Rendezvous {
            var first: CheckedContinuation<Void, Never>?
            func meet() async {
                if let first { first.resume() }
                else { await withCheckedContinuation { first = $0 } }
            }
        }
        let fixture = Fixture()
        defer { fixture.clean() }
        let files = FileManager.default
        try files.createDirectory(at: fixture.root, withIntermediateDirectories: false)
        let member = fixture.root.appendingPathComponent("fixture")
        try files.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: member)
        let archive = fixture.root.appendingPathComponent("fixture.zip")
        let zip = try SystemCommandRunner().run(URL(fileURLWithPath: "/usr/bin/zip"),
            ["-qj", archive.path, member.path], environment: [:], currentDirectory: nil)
        XCTAssertEqual(zip.status, 0)
        let release = fixture.release(try Data(contentsOf: archive), executableBytes: try Data(contentsOf: member).count)
        defer { fixture.dispose(release) }
        let tool = fixture.installer
        try files.createDirectory(at: tool.directory.deletingLastPathComponent(), withIntermediateDirectories: true)
        let ready = Rendezvous()
        async let first = tool.install(release, transport: fixture.transport) { _ in await ready.meet() }
        async let second = tool.install(release, transport: fixture.transport) { _ in await ready.meet() }
        let results = try await [first, second]
        XCTAssertEqual(results, [tool.installedExecutable, tool.installedExecutable])
    }

    func testNextDownloadReapsOnlyAbandonedPrivateStaging() async throws {
        let fixture = Fixture()
        defer { fixture.clean() }
        let files = FileManager.default
        let tool = fixture.installer
        let parent = tool.directory.deletingLastPathComponent()
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        let stale = parent.appendingPathComponent(".download-\(UUID())", isDirectory: true)
        let live = parent.appendingPathComponent(".download-\(UUID())", isDirectory: true)
        let foreign = parent.appendingPathComponent(".download-keep", isDirectory: true)
        for stage in [stale, live, foreign] {
            try files.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let name = stage == stale ? "download.part" : "download.zip"
            try Data([42]).write(to: stage.appendingPathComponent(name))
        }
        let fd = open(live.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        XCTAssertGreaterThanOrEqual(fd, 0)
        defer { close(fd) }
        XCTAssertEqual(flock(fd, LOCK_EX | LOCK_NB), 0)
        let release = fixture.release(nil)
        do {
            _ = try await tool.install(release, transport: fixture.transport, available: { _ in 0 })
            XCTFail("Installed without space")
        } catch { XCTAssertEqual(error as? RcloneDownload.Failure, .space) }
        XCTAssertFalse(files.fileExists(atPath: stale.path))
        XCTAssertTrue(files.fileExists(atPath: live.path))
        XCTAssertTrue(files.fileExists(atPath: foreign.path))
    }
}

/// Stands for Apple's code signing in these tests: only the exact bytes of the system's `true` are "signed"
/// (`MacCodeSignatureVerifierTests` checks the real verifier on a Mac).
private struct FixtureSignature: ExecutableVerifier {
    let signed: Data
    func hasValidSignature(_ url: URL) -> Bool { (try? Data(contentsOf: url)) == signed }
}
