#!/usr/bin/env python3
"""Check the real update coordinator against an offline, synthetic release bundle."""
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
import OortLibrary

enum SeleneConfirmButton { case confirm, cancel }
enum AppDelegate { @MainActor static var relaunchScheduled = false }

@MainActor enum ReleaseFixture {
    static let preferences = UserDefaults(suiteName:
        URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("update-preferences").path)!
    static var now = Date(timeIntervalSince1970: 1_000_000)
    static var minimum = "9999"
    static var version = "9.0.0"
    static var offline = false

    static func response(for request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url!
        precondition(url.absoluteString == "https://api.github.com/repos/sofianbll/oort-nx/releases/latest")
        if offline { throw URLError(.notConnectedToInternet) }
        let body = Data("""
        {"tag_name":"v\(version)","body":"Test notes.\\n<!-- nxlibrary-requires macos=\(minimum) -->",
         "assets":[{"name":"Oort-NX-\(version).zip","size":16,
          "browser_download_url":"https://github.com/sofianbll/oort-nx/releases/download/v\(version)/Oort-NX-\(version).zip",
          "digest":"sha256:0000000000000000000000000000000000000000000000000000000000000000"}]}
        """.utf8)
        return (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    static func awaitResult(_ updater: AppUpdater) async {
        precondition(updater.state == .checking, "the release check did not start")
        for await state in updater.$state.values where state != .checking { return }
        preconditionFailure("the release check produced no result")
    }
}

@main struct UpdateWaitProbe {
    @MainActor static func main() async throws {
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
        for await state in updater.$state.values {
            if case .failed = state { break }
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
        print("Verified update survives a running game and lease contention; retry rejects a changed ZIP; "
              + "a macOS too old downloads nothing: PASS")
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
        if failures > 0 { exit(1) }
        print("Incompatible at launch and the next day; compatible offer and Later; offline and Retry: PASS")
    }
}
'''

with tempfile.TemporaryDirectory(prefix="oort-update-wait-") as path:
    scratch = Path(path).resolve()
    app = scratch / "Fixture.app/Contents"
    executable = app / "MacOS/probe"
    executable.parent.mkdir(parents=True)
    (app / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": "invalid.oort.update-fixture",
        "CFBundleExecutable": "probe", "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": "1.0.0", "NXLibraryRelease": True,
    }))
    main = scratch / "Probe.swift"
    main.write_text(HOST)
    updater = scratch / "AppUpdater.swift"
    # Use the same coordinator with a disposable bundle, preferences, clock and release response.
    source = (ROOT / "apps/mac/OortMac/Services/AppUpdater.swift").read_text()
    for original, fixture in {
        "private func install(staged:": "func install(staged:",
        "@Published private(set) var state: State": "@Published var state: State",
        'AppData.supportRoot.appendingPathComponent("Temp/Update")':
            'URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Update")',
        "AppUpdate.repository()": "AppUpdate.repository(defaults: ReleaseFixture.preferences)",
        "private let defaults = AppData.preferences": "private let defaults = ReleaseFixture.preferences",
        "URLSession.shared.data(for: request)": "ReleaseFixture.response(for: request)",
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
