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
        static let member = "release/fixture"
        // Minimal PE32+ console executable (xor eax, eax; ret). No test runs it.
        static let executable: Data = {
            var bytes = Data(repeating: 0, count: 1024)
            let fields: [(Int, [UInt8])] = [
                (0, [77, 90]), (60, [64]), (64, [80, 69, 0, 0, 100, 134, 1]), (84, [240, 0, 35]),
                (88, [11, 2, 0, 0, 0, 2]), (104, [0, 16, 0, 0, 0, 16]),
                (112, [0, 0, 0, 64, 1, 0, 0, 0, 0, 16, 0, 0, 0, 2]), (128, [6]), (136, [6]),
                (144, [0, 32, 0, 0, 0, 2]), (156, [3]), (160, [0, 0, 16]), (168, [0, 16]),
                (176, [0, 0, 16]), (184, [0, 16]), (196, [16]),
                (328, [46, 116, 101, 120, 116, 0, 0, 0, 3, 0, 0, 0, 0, 16, 0, 0, 0, 2, 0, 0, 0, 2,
                       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 32, 0, 0, 96]),
                (512, [49, 192, 195]),
            ]
            for (offset, field) in fields { bytes.replaceSubrange(offset..<(offset + field.count), with: field) }
            return bytes
        }()
        static let otherSignedExecutable = executable + Data([1])
        static let unsignedExecutable = executable + Data([2])

        // ZIPs of the executable above and a decoy with either a distinct path or the same member name.
        func archive(ambiguous: Bool = false) throws -> Data {
            let unique = """
                UEsDBBQAAAAIAAAAIQDCAItXWQAAAAAEAAAPAAAAcmVsZWFzZS9maXh0dXJl841iIBs4AHGAKwNDShsjivgHBmUGbiYggwlJ
                UACKgdoYYXygPBtUGkYzKCD0McM1IihMPgpzwIBeSWpFCQPUzVC/ofifAey1BDo7iyAwPHB4oJ0wCgYQAABQSwMEFAAAAAgA
                AAAhACUHIAkJAAAABwAAAA0AAABvdGhlci9maXh0dXJlS0lNzq/k5QIAUEsBAhQDFAAAAAgAAAAhAMIAi1dZAAAAAAQAAA8A
                AAAAAAAAAAAAAMCBAAAAAHJlbGVhc2UvZml4dHVyZVBLAQIUAxQAAAAIAAAAIQAlByAJCQAAAAcAAAANAAAAAAAAAAAAAADA
                gYYAAABvdGhlci9maXh0dXJlUEsFBgAAAAACAAIAeAAAALoAAAAAAA==
                """
            let duplicate = """
                UEsDBBQAAAAIAAAAIQDCAItXWQAAAAAEAAAPAAAAcmVsZWFzZS9maXh0dXJl841iIBs4AHGAKwNDShsjivgHBmUGbiYggwlJ
                UACKgdoYYXygPBtUGkYzKCD0McM1IihMPgpzwIBeSWpFCQPUzVC/ofifAey1BDo7iyAwPHB4oJ0wCgYQAABQSwMEFAAAAAgA
                AAAhACUHIAkJAAAABwAAAA8AAAByZWxlYXNlL2ZpeHR1cmVLSU3Or+TlAgBQSwECFAMUAAAACAAAACEAwgCLV1kAAAAABAAA
                DwAAAAAAAAAAAAAAwIEAAAAAcmVsZWFzZS9maXh0dXJlUEsBAhQDFAAAAAgAAAAhACUHIAkJAAAABwAAAA8AAAAAAAAAAAAA
                AMCBhgAAAHJlbGVhc2UvZml4dHVyZVBLBQYAAAAAAgACAHoAAAC8AAAAAAA=
                """
            return try XCTUnwrap(Data(base64Encoded: ambiguous ? duplicate : unique, options: .ignoreUnknownCharacters))
        }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rclone-test-\(UUID())", isDirectory: true)
        var installer: RcloneDownload { installer(acceptingSignature: true) }
        var candidate: URL { installer.directory.appendingPathComponent(OortSystem.managedRcloneName) }
        func installer(acceptingSignature: Bool) -> RcloneDownload {
            .init(supportRoot: root.appendingPathComponent("Support", isDirectory: true),
                  expectedSHA256: SHA256.hash(data: Self.executable).map { String(format: "%02x", $0) }.joined(),
                  verifier: FixtureSignature(accepts: acceptingSignature))
        }
        func writeExecutable(_ bytes: Data, to url: URL) throws {
            try bytes.write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            XCTAssertTrue(RcloneStorageBackend.isExecutable(url))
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
                          member: Self.member, executableBytes: executableBytes)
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
        let bytes = Fixture.executable
        let zipBytes = try fixture.archive()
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
        XCTAssertEqual(try Data(contentsOf: installed), bytes)
        let extras = try files.contentsOfDirectory(atPath: fixture.installer.directory.deletingLastPathComponent().path)
        XCTAssertEqual(extras, [fixture.installer.directory.lastPathComponent])
        try Data().write(to: fixture.installer.directory.appendingPathComponent("rclone.conf"))
        XCTAssertNil(fixture.installer.installedExecutable)
        XCTAssertThrowsError(try fixture.installer.moveInstalledCopyToTrash())
    }

    func testAmbiguousArchiveDoesNotPublish() async throws {
        let fixture = Fixture()
        defer { fixture.clean() }
        let release = fixture.release(try fixture.archive(ambiguous: true), executableBytes: Fixture.executable.count)
        defer { fixture.dispose(release) }
        do {
            _ = try await fixture.installer.install(release, transport: fixture.transport)
            XCTFail("Published an archive with two occurrences of the pinned member")
        } catch { XCTAssertEqual(error as? RcloneDownload.Failure, .integrity) }
        fixture.nothingInstalled()
    }

    func testRemovalDoesNotTouchUnownedOrSymlinkedCopy() throws {
        let fixture = Fixture()
        defer { fixture.clean() }
        let files = FileManager.default
        try files.createDirectory(at: fixture.installer.directory, withIntermediateDirectories: true)
        let candidate = fixture.candidate
        try fixture.writeExecutable(Fixture.executable, to: candidate)
        XCTAssertNil(fixture.installer.installedExecutable)
        XCTAssertThrowsError(try fixture.installer.moveInstalledCopyToTrash())
        XCTAssertTrue(files.fileExists(atPath: candidate.path))

        try Data().write(to: fixture.installer.directory.appendingPathComponent("oort-install"))
        XCTAssertEqual(fixture.installer.installedExecutable, candidate)
        let parent = fixture.installer.directory.deletingLastPathComponent()
        let elsewhere = fixture.root.appendingPathComponent("external", isDirectory: true)
        try files.moveItem(at: parent, to: elsewhere)
        try NativeFileFixture.withDirectoryLink(at: parent, to: elsewhere) {
            XCTAssertNil(fixture.installer.installedExecutable)
            XCTAssertThrowsError(try fixture.installer.moveInstalledCopyToTrash())
            XCTAssertTrue(files.fileExists(atPath: candidate.path))
        }
    }

    func testReceiptDoesNotMakeAnUnsignedExecutableAvailable() throws {
        let fixture = Fixture()
        defer { fixture.clean() }
        let files = FileManager.default
        try files.createDirectory(at: fixture.installer.directory, withIntermediateDirectories: true)
        let candidate = fixture.candidate
        try fixture.writeExecutable(Fixture.unsignedExecutable, to: candidate)
        XCTAssertFalse(FixtureSignature(accepts: true).hasValidSignature(candidate))
        try Data().write(to: fixture.installer.directory.appendingPathComponent("oort-install"))
        XCTAssertNil(fixture.installer.installedExecutable)
    }

    func testManagedReceiptCannotAuthorizeADifferentSignedExecutable() throws {
        let fixture = Fixture()
        defer { fixture.clean() }
        let tool = fixture.installer
        let files = FileManager.default
        try files.createDirectory(at: tool.directory, withIntermediateDirectories: true)
        let candidate = fixture.candidate
        try fixture.writeExecutable(Fixture.executable, to: candidate)
        try Data().write(to: tool.directory.appendingPathComponent("oort-install"))
        XCTAssertEqual(tool.installedExecutable, candidate)
        let launch = try tool.launchable()
        try files.removeItem(at: candidate)
        try fixture.writeExecutable(Fixture.otherSignedExecutable, to: candidate)
        XCTAssertTrue(FixtureSignature(accepts: true).hasValidSignature(candidate))
        XCTAssertNil(tool.installedExecutable, "A different signed file passed the managed resolver")
        XCTAssertThrowsError(try tool.launchable())
        XCTAssertEqual(try Data(contentsOf: launch.url), Fixture.executable)
        let external = fixture.root.appendingPathComponent(candidate.lastPathComponent)
        try fixture.writeExecutable(Fixture.otherSignedExecutable, to: external)
        XCTAssertEqual(try RcloneDownload.launchable(external).url.path, external.path)
    }

    func testConcurrentInstallersBothReturnTheVerifiedCopy() async throws {
        actor Rendezvous {
            var waiting: [CheckedContinuation<Void, Never>] = []
            var opened = false
            func meet() async {
                if !opened { await withCheckedContinuation { waiting.append($0) } }
            }
            func open() {
                opened = true
                for task in waiting { task.resume() }
                waiting.removeAll()
            }
        }
        let fixture = Fixture()
        defer { fixture.clean() }
        let files = FileManager.default
        let release = fixture.release(try fixture.archive(), executableBytes: Fixture.executable.count)
        defer { fixture.dispose(release) }
        let tool = fixture.installer
        try files.createDirectory(at: tool.directory.deletingLastPathComponent(), withIntermediateDirectories: true)
        let ready = Rendezvous()
        let both = expectation(description: "Both downloads reached the commit gate")
        both.expectedFulfillmentCount = 2
        let progress: @MainActor @Sendable (Double) async -> Void = { _ in
            both.fulfill()
            await ready.meet()
        }
        async let first = tool.install(release, transport: fixture.transport, progress: progress)
        async let second = tool.install(release, transport: fixture.transport, progress: progress)
        await fulfillment(of: [both], timeout: 8)
        await ready.open()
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
            try OortSystem.makeCredentialDirectory(stage)
            let name = stage == stale ? "download.part" : "download.zip"
            try Data([42]).write(to: stage.appendingPathComponent(name))
        }
        let lease = try OortSystem.DirectoryLease(live)
        defer { withExtendedLifetime(lease) {} }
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

extension RcloneDownloadTests {
    /// Only the two predetermined byte sequences stand for a valid signature; no executable is launched.
    private struct FixtureSignature: ExecutableVerifier {
        let accepts: Bool
        func hasValidSignature(_ url: URL) -> Bool {
            guard accepts, let bytes = try? Data(contentsOf: url) else { return false }
            return bytes == Fixture.executable || bytes == Fixture.otherSignedExecutable
        }
    }
}
