#!/usr/bin/env python3
"""Check the real update coordinator against an offline, synthetic release bundle.

The preparation of a downloaded update is exercised too: a stand-in extractor records what it is given, so a wrong or
absent digest must stop before extraction and an unsigned bundle must stop after it."""
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[4]
import sys  # noqa: E402
sys.path.insert(0, str(ROOT / "scripts"))
import names  # noqa: E402  architecture/names.json
import probe_start  # noqa: E402  every probe that links the core starts in ProbeStart.swift
BIN = ROOT / ".build/debug"
HOST = r'''
import AppKit
import Combine
import CryptoKit
import OortLibrary
import os

enum SeleneConfirmButton { case confirm, cancel }
enum AppDelegate { @MainActor static var relaunchScheduled = false }

@MainActor enum ReleaseFixture {
    static let preferences = UserDefaults(suiteName:
        URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("update-preferences").path)!
    static var now = Date(timeIntervalSince1970: 1_000_000)
    static var minimum = "9999"
    static var version = "9.0.0"
    static var offline = false
    static var moved = false
    static let latest = URL(string: "https://api.github.com/repos/sofianbll/oort-nx/releases/latest")!
    static let movedLatest = URL(string: "https://api.github.com/repositories/1/releases/latest")!

    static func body() -> Data {
        Data("""
        {"tag_name":"v\(version)","body":"Test notes.\\n<!-- nxlibrary-requires macos=\(minimum) -->",
         "assets":[{"name":"Oort-NX-\(version).zip","size":16,
          "browser_download_url":"https://github.com/sofianbll/oort-nx/releases/download/v\(version)/Oort-NX-\(version).zip",
          "digest":"sha256:0000000000000000000000000000000000000000000000000000000000000000"}]}
        """.utf8)
    }

    static func awaitResult(_ updater: AppUpdater) async {
        precondition(updater.state == .checking, "the release check did not start")
        for await state in updater.$state.values where state != .checking { return }
        preconditionFailure("the release check produced no result")
    }
}

/// Answers the shared session as GitHub would, with no network.
final class GitHubFixture: URLProtocol, @unchecked Sendable {
    /// Set: the answer goes on for `endlessChunks` unless the reader stops it.
    nonisolated(unsafe) static var endless = false
    static let chunk = Data(repeating: 0x20, count: 256 * 1024), endlessChunks = 64
    static let sent = OSAllocatedUnfairLock(initialState: 0)
    private let stopped = OSAllocatedUnfairLock(initialState: false)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { stopped.withLock { $0 = true } }

    private func answer(_ url: URL, _ status: Int, _ headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    override func startLoading() {
        let url = request.url!
        if Self.endless {
            client?.urlProtocol(self, didReceive: answer(url, 200), cacheStoragePolicy: .notAllowed)
            DispatchQueue.global().async { [self] in
                for _ in 0..<Self.endlessChunks where !stopped.withLock({ $0 }) {
                    Self.sent.withLock { $0 += Self.chunk.count }
                    client?.urlProtocol(self, didLoad: Self.chunk)
                    Thread.sleep(forTimeInterval: 0.005)
                }
                if !stopped.withLock({ $0 }) { client?.urlProtocolDidFinishLoading(self) }
            }
            return
        }
        Task { @MainActor in
            if ReleaseFixture.offline {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
                return
            }
            if ReleaseFixture.moved, url == ReleaseFixture.latest {
                let redirect = answer(url, 301, ["Location": ReleaseFixture.movedLatest.absoluteString])
                client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: ReleaseFixture.movedLatest), redirectResponse: redirect)
                // A session that does not follow the redirect gets this answer instead.
                client?.urlProtocol(self, didReceive: redirect, cacheStoragePolicy: .notAllowed)
                client?.urlProtocolDidFinishLoading(self)
                return
            }
            precondition(url == (ReleaseFixture.moved ? ReleaseFixture.movedLatest : ReleaseFixture.latest), "\(url)")
            client?.urlProtocol(self, didReceive: answer(url, 200), cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: ReleaseFixture.body())
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

@main struct UpdateWaitProbe {
    @MainActor static func main() async throws {
        URLProtocol.registerClass(GitHubFixture.self)
        let scratch = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let folder = scratch.appendingPathComponent("Update")
        let staged = folder.appendingPathComponent("unpacked/Oort NX.app")
        let zip = folder.appendingPathComponent("Oort-NX-9.0.0.zip")
        try FileManager.default.createDirectory(at: staged, withIntermediateDirectories: true)
        try Data("verified fixture".utf8).write(to: zip)
        let release = AppUpdate.parseRelease(Data("""
        {"tag_name":"v9.0.0","assets":[{"name":"Oort-NX-9.0.0.zip","size":16,
          "browser_download_url":"https://github.com/Bium23/NxLibrary/releases/download/v9.0.0/Oort-NX-9.0.0.zip",
          "digest":"sha256:0000000000000000000000000000000000000000000000000000000000000000"}]}
        """.utf8))!
        let updater = AppUpdater()
        precondition(updater.installation == .ok)
        updater.blockedReason = { .other("Fixture game is running") }
        updater.acquireInstallLease = { fatalError("The game is running; do not acquire a lease") }
        updater.install(staged: staged, folder: folder, release: release)
        guard FileManager.default.fileExists(atPath: zip.path) else {
            fputs("FAIL: a game blocked installation and the verified archive was deleted.\n", stderr)
            exit(1)
        }
        precondition(updater.state == .readyToInstall(release) && updater.canInstallRelease)
        updater.checkNow()
        precondition(updater.state == .readyToInstall(release))
        updater.confirmDialog() // Still blocked. No download, verification or swap.
        precondition(FileManager.default.fileExists(atPath: zip.path))
        updater.blockedReason = { nil }
        updater.acquireInstallLease = { nil } // Another operation wins the lease.
        updater.install(staged: staged, folder: folder, release: release)
        precondition(updater.state == .readyToInstall(release))
        precondition(FileManager.default.fileExists(atPath: zip.path))
        updater.acquireInstallLease = { fatalError("A changed archive must not reach installation") }
        updater.confirmDialog()
        precondition(updater.state == .verifying, "retry uses the existing archive, not a new download")
        let failedBy = ContinuousClock.now + .seconds(20)
        while ContinuousClock.now < failedBy {
            if case .failed = updater.state { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard case .failed = updater.state else {
            fputs("FAIL: verification of the changed archive did not fail within 20 s, state: \(updater.state)\n", stderr)
            exit(1)
        }
        precondition(!FileManager.default.fileExists(atPath: zip.path))
        // The release needs a macOS no Mac has: refused when Update is pressed, with nothing downloaded and no Retry.
        let tooNew = AppUpdate.parseRelease(Data("""
        {"tag_name":"v9.0.0","body":"Notes.\\n<!-- nxlibrary-requires xcode=27.1 engine=abc macos=9999 -->",
          "assets":[{"name":"Oort-NX-9.0.0.zip","size":16,
          "browser_download_url":"https://github.com/Bium23/NxLibrary/releases/download/v9.0.0/Oort-NX-9.0.0.zip",
          "digest":"sha256:0000000000000000000000000000000000000000000000000000000000000000"}]}
        """.utf8))!
        updater.state = .available(tooNew)
        updater.offerFocus = .cancel // Pressed with the pointer on an offer that opened by itself.
        precondition(updater.canInstallRelease)
        updater.confirmDialog()
        let refusal = updater.state
        guard case .needsNewerMacOS(version: "9.0.0", minimum: "9999", running: let running) = refusal, !running.isEmpty,
              !updater.dialogHasSecondaryButton else {
            fputs("FAIL: a macOS too old is shown as a failure with Retry: \(updater.state)\n", stderr)
            exit(1)
        }
        precondition(updater.isCheckPresented && updater.offerFocus == .confirm, "OK is the only answer and has the focus")
        precondition(!FileManager.default.fileExists(atPath: folder.path), "nothing is downloaded")
        updater.confirmDialog()
        precondition(!updater.isCheckPresented && updater.state == refusal, "OK closes the dialog and starts nothing")

        // The preparation itself: the digest is checked before anything is extracted, the signature after.
        // The extractor is a stand-in script in the app's own runtime folder, so what it is given is recorded.
        func require(_ condition: Bool, _ message: String) {
            if !condition { fputs("FAIL: \(message)\n", stderr); exit(1) }
        }
        let fm = FileManager.default
        guard let resources = Bundle.main.resourceURL else { fputs("FAIL: the fixture app has no Resources.\n", stderr); exit(1) }
        let python = resources.appendingPathComponent("Runtime/python/bin/python3")
        let work = scratch.appendingPathComponent("Prepare")
        let preparedZip = work.appendingPathComponent("Oort-NX-9.0.0.zip")
        let unpacked = work.appendingPathComponent("unpacked")
        let calls = scratch.appendingPathComponent("extractor-arguments")
        let archive = Data("synthetic update archive".utf8)
        let goodDigest = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
        func fixtureRelease(digest: String?) -> AppUpdate.Release {
            var parsed = AppUpdate.parseRelease(Data("""
            {"tag_name":"v9.0.0","assets":[{"name":"Oort-NX-9.0.0.zip","size":24,
              "browser_download_url":"https://github.com/Bium23/NxLibrary/releases/download/v9.0.0/Oort-NX-9.0.0.zip",
              "digest":"sha256:\(goodDigest)"}]}
            """.utf8))!
            parsed.digest = digest
            return parsed
        }
        func fixtureApp(signed: Bool, minimumOS: String? = nil) throws -> URL {
            let app = scratch.appendingPathComponent("app-\(signed)-\(minimumOS ?? "any")/\(AppUpdate.bundleName)")
            let executable = app.appendingPathComponent("Contents/MacOS/NXLibrary")
            let resource = app.appendingPathComponent("Contents/Resources/check.txt")
            try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.createDirectory(at: resource.deletingLastPathComponent(), withIntermediateDirectories: true)
            var info: [String: Any] = ["CFBundleIdentifier": AppDataProfile.identifier, "CFBundleExecutable": "NXLibrary",
                                       "CFBundleShortVersionString": "9.0.0", AppUpdate.releaseMarker: true]
            if let minimumOS { info["LSMinimumSystemVersion"] = minimumOS }
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: app.appendingPathComponent("Contents/Info.plist"))
            try Data("original".utf8).write(to: resource)
            if signed {
                try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: executable)
                let signer = Process()
                signer.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
                signer.arguments = ["--force", "--sign", "-", app.path]
                signer.standardOutput = FileHandle.nullDevice
                signer.standardError = FileHandle.nullDevice
                let waitForSigner = try signer.runWithExitWait()
                waitForSigner()
                require(signer.terminationStatus == 0, "the fixture app could not be signed")
            } else {
                try Data("#!/bin/sh\n".utf8).write(to: executable)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
            }
            return app
        }
        func attempt(_ candidate: AppUpdate.Release, extracting app: URL?, leftover: URL? = nil) throws
            -> Result<URL, AppUpdater.PreparationError> {
            try? fm.removeItem(at: work)
            try? fm.removeItem(at: calls)
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            try archive.write(to: preparedZip)
            if let leftover {
                try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
                try fm.copyItem(at: leftover, to: unpacked.appendingPathComponent(AppUpdate.bundleName))
            }
            let unpack = app.map {
                "mkdir -p \"$5\" && /usr/bin/ditto --noextattr --noqtn \"\($0.path)\" \"$5/\(AppUpdate.bundleName)\"\n"
            } ?? ""
            try fm.createDirectory(at: python.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("#!/bin/sh\nprintf '%s\\n' \"$@\" > \"\(calls.path)\"\n\(unpack)exit 0\n".utf8).write(to: python)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: python.path)
            return AppUpdater.prepare(zip: preparedZip, release: candidate, folder: work,
                                      runningOS: ProcessInfo.processInfo.operatingSystemVersion)
        }
        func failure(_ result: Result<URL, AppUpdater.PreparationError>) -> String? {
            if case .failure(let error) = result { return error.message }
            return nil
        }
        let signedApp = try fixtureApp(signed: true), unsignedApp = try fixtureApp(signed: false)
        let right = fixtureRelease(digest: "sha256:" + goodDigest)

        // A wrong or absent digest stops the install before the archive reaches the extractor.
        let digestRefusal = L10n.text("The download did not match the release; nothing was changed.")
        for (name, candidate) in [("wrong", fixtureRelease(digest: "sha256:" + String(repeating: "0", count: 64))),
                                  ("missing", fixtureRelease(digest: nil))] {
            let result = try attempt(candidate, extracting: signedApp)
            require(failure(result) == digestRefusal, "a \(name) digest was not refused by the digest check: \(result)")
            require(!fm.fileExists(atPath: calls.path), "a \(name) digest still reached the extractor")
        }

        // The right digest and an unsigned bundle: extracted, then stopped by the signature check.
        let unsignedResult = try attempt(right, extracting: unsignedApp)
        require(failure(unsignedResult) == L10n.text("The app signature could not be verified; nothing was changed."),
                "an unsigned bundle was not refused by the signature check: \(unsignedResult)")
        let arguments = ((try? String(contentsOf: calls, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        require(arguments.count == 5 && arguments[0] == "-I" && arguments[1] == "-B"
                && URL(fileURLWithPath: arguments[2]).lastPathComponent == "validate_update.py"
                && arguments[3] == preparedZip.path && arguments[4] == unpacked.path,
                "the extractor was given \(arguments)")

        // The same, signed: prepared, so the two refusals above come from the checks and not from the fixture.
        let prepared = try attempt(right, extracting: signedApp)
        guard case .success(let placed) = prepared, placed.path == unpacked.appendingPathComponent(AppUpdate.bundleName).path else {
            fputs("FAIL: a correct digest and a signed bundle were not prepared: \(prepared)\n", stderr)
            exit(1)
        }

        // A staged app left by an earlier attempt is never trusted: the archive is extracted again.
        let leftover = try attempt(right, extracting: nil, leftover: signedApp)
        require(failure(leftover) == L10n.format("The download is not a valid Arcane %@; nothing was changed.", ["9.0.0"]),
                "an app left on disk was used instead of a new extraction: \(leftover)")
        require(!fm.fileExists(atPath: unpacked.path), "the app left on disk was not removed")

        // A bundle that needs a newer macOS is named as such, not as a damaged download.
        let tooOldResult = try attempt(right, extracting: try fixtureApp(signed: false, minimumOS: "9999"))
        require(failure(tooOldResult) == L10n.format("Arcane %@ needs macOS %@ or later; nothing was changed.", ["9.0.0", "9999"]),
                "a bundle for a newer macOS was not named: \(tooOldResult)")
        print("Verified update survives a running game and lease contention; retry rejects a changed ZIP; "
              + "a macOS too old downloads nothing; the digest and the signature are checked in order: PASS")
        await checkReleaseOffers(folder: folder)
    }

    @MainActor static func checkReleaseOffers(folder: URL) async {
        var failures = 0
        func require(_ condition: Bool, _ message: String) {
            if !condition { print("FAIL: \(message)"); failures += 1 }
        }

        let runningOS = ProcessInfo.processInfo.operatingSystemVersion
        let refusal: AppUpdateState = .needsNewerMacOS(version: "9.0.0", minimum: "9999", running: AppUpdate.label(runningOS))
        let day: TimeInterval = 24 * 3600
        let first = AppUpdater()
        first.checkAtLaunch(enabled: true)
        await ReleaseFixture.awaitResult(first)
        require(first.state == refusal, "About names the macOS requirement after the automatic check")
        require(first.offer == nil && !first.isCheckPresented, "an incompatible release must not open a dialog at launch")

        ReleaseFixture.now = ReleaseFixture.now.addingTimeInterval(day)
        let nextDay = AppUpdater()
        nextDay.checkAtLaunch(enabled: true)
        await ReleaseFixture.awaitResult(nextDay)
        require(nextDay.state == refusal && nextDay.offer == nil && !nextDay.isCheckPresented,
                "a fresh launch 24 hours later must still keep the incompatibility in About")

        nextDay.checkNow()
        await ReleaseFixture.awaitResult(nextDay)
        require(nextDay.state == refusal && nextDay.isCheckPresented && nextDay.offer == nil
                && !nextDay.canInstallRelease && !nextDay.dialogHasSecondaryButton && nextDay.offerFocus == .confirm,
                "Check now presents the macOS requirement with only OK and no install action")
        if nextDay.state == refusal {
            nextDay.confirmDialog()
            require(!nextDay.isCheckPresented && nextDay.state == refusal, "OK leaves the About status in place")
        }
        require(!FileManager.default.fileExists(atPath: folder.path), "no archive is downloaded for the incompatible release")

        ReleaseFixture.minimum = AppUpdate.label(runningOS)
        ReleaseFixture.version = "9.0.1"
        ReleaseFixture.now = ReleaseFixture.now.addingTimeInterval(day)
        let compatible = AppUpdater()
        compatible.checkAtLaunch(enabled: true)
        await ReleaseFixture.awaitResult(compatible)
        require(compatible.offer?.version == "9.0.1" && compatible.canInstallRelease
                && compatible.offerFocus == .cancel, "a compatible release still opens the usual offer with Later focused")

        ReleaseFixture.now = ReleaseFixture.now.addingTimeInterval(3600)
        compatible.later()
        require(compatible.offer == nil, "Later closes the offer")

        ReleaseFixture.now = ReleaseFixture.now.addingTimeInterval(day - 3600)
        let postponed = AppUpdater()
        postponed.checkAtLaunch(enabled: true)
        await ReleaseFixture.awaitResult(postponed)
        require(postponed.offer == nil && postponed.release?.version == "9.0.1",
                "Later suppresses the same compatible release for 24 hours, while About still offers it")
        postponed.checkNow()
        await ReleaseFixture.awaitResult(postponed)
        require(postponed.isCheckPresented && postponed.offer == nil && postponed.canInstallRelease
                && postponed.dialogHasSecondaryButton && postponed.release?.version == "9.0.1",
                "Check now still presents a compatible release during the Later delay")
        postponed.later()

        ReleaseFixture.now = ReleaseFixture.now.addingTimeInterval(day)
        let eligibleAgain = AppUpdater()
        eligibleAgain.checkAtLaunch(enabled: true)
        await ReleaseFixture.awaitResult(eligibleAgain)
        require(eligibleAgain.offer?.version == "9.0.1", "the compatible offer returns after the Later and check delays")

        ReleaseFixture.offline = true
        let offline = AppUpdater()
        offline.checkNow()
        await ReleaseFixture.awaitResult(offline)
        require(offline.state == .offline && offline.isCheckPresented && offline.offer == nil
                && !FileManager.default.fileExists(atPath: folder.path),
                "offline is distinct from a GitHub error, presents Retry, and downloads nothing")
        if offline.state == .offline {
            ReleaseFixture.offline = false
            offline.confirmDialog()
            await ReleaseFixture.awaitResult(offline)
            require(offline.release?.version == "9.0.1", "Retry returns to the available release when the connection recovers")
        }

        // A repository that moved answers with a redirect inside GitHub's API: the check follows it.
        ReleaseFixture.moved = true
        let moved = AppUpdater()
        moved.checkNow()
        await ReleaseFixture.awaitResult(moved)
        require(moved.release?.version == "9.0.1", "a repository that moved still gives its release: \(moved.state)")
        ReleaseFixture.moved = false

        // An answer that goes on past the limit is dropped there, not kept in memory.
        GitHubFixture.endless = true
        let huge = AppUpdater()
        huge.checkNow()
        await ReleaseFixture.awaitResult(huge)
        require(huge.state == .failed(L10n.text("The update could not be verified. Try again later.")),
                "an oversized answer cannot be verified: \(huge.state)")
        let whole = GitHubFixture.chunk.count * GitHubFixture.endlessChunks, read = GitHubFixture.sent.withLock { $0 }
        require(read < whole / 2, "an oversized answer was read past its limit: \(read) of \(whole) bytes")
        if failures > 0 { exit(1) }
        print("Incompatible at launch and the next day; compatible offer and Later; offline and Retry; "
              + "a moved repository; an oversized answer: PASS")
    }
}
'''

with tempfile.TemporaryDirectory(prefix="oort-update-wait-") as path:
    scratch = Path(path).resolve()
    app = scratch / "Fixture.app/Contents"
    executable = app / "MacOS/probe"
    executable.parent.mkdir(parents=True)
    (app / "Resources").mkdir()  # the preparation reads the runtime and the extractor from here
    (app / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": "invalid.oort.update-fixture",
        "CFBundleExecutable": "probe", "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": "1.0.0", "NXLibraryRelease": True,
    }))
    main = scratch / "Probe.swift"
    main.write_text(HOST)
    updater = scratch / "AppUpdater.swift"
    # Use the same coordinator with a disposable bundle, preferences and clock; GitHubFixture answers its requests.
    source = (ROOT / "apps/mac/OortMac/Services/AppUpdater.swift").read_text()
    for original, fixture in {
        "private func install(staged:": "func install(staged:",
        "nonisolated private static func prepare(": "nonisolated static func prepare(",
        "private struct PreparationError: Error {": "struct PreparationError: Error {",
        "@Published private(set) var state: State": "@Published var state: State",
        'AppData.supportRoot.appendingPathComponent("Temp/Update")':
            'URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Update")',
        "AppUpdate.repository()": "AppUpdate.repository(defaults: ReleaseFixture.preferences)",
        "private let defaults = AppData.preferences": "private let defaults = ReleaseFixture.preferences",
        "Date()": "ReleaseFixture.now",
    }.items():
        if original not in source:
            raise RuntimeError(f"Fixture boundary disappeared: {original}")
        source = source.replace(original, fixture)
    updater.write_text(source)
    env = dict(os.environ, HOME=str(scratch), CFFIXED_USER_HOME=str(scratch), PACKAGE_RESOURCE_BUNDLE_PATH=str(BIN))
    subprocess.run(["xcrun", "swiftc", "-j", "1", "-parse-as-library", "-I", str(BIN),
                    str(main), str(updater), str(ROOT / "apps/mac/OortMac/Services/AppUpdate+Install.swift"),
                    *probe_start.core(BIN),
                    "-o", str(executable)], cwd=ROOT, env=env, check=True)
    subprocess.run(["sandbox-exec", "-p", "(version 1) (allow default) (deny network*)",
                    str(executable), str(scratch)], cwd=scratch, env=env, check=True, timeout=30)
