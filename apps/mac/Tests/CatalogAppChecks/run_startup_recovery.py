#!/usr/bin/env python3
"""Exercise the actual startup recovery coordinator with isolated catalogs, no windows.

Only profile selection/preparation and shell construction are substituted. The
catalog, conflict candidates, archives and recovery operations are real Core I/O.
"""
from pathlib import Path
import fcntl
import os
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(ROOT / "scripts"))
import names  # noqa: E402  architecture/names.json
import probe_start  # noqa: E402  every probe that links the core starts in ProbeStart.swift
BIN = ROOT / '.build/debug'
source = (ROOT / 'apps/mac/OortMac/Views/Launch/DevelopmentStartupView.swift').read_text()
start = source.index('@MainActor\nfinal class DevelopmentStartup:')
end = source.index('\n/// Bootstrap has no app stores', start)
coordinator = source[start:end]

host = r'''
import Foundation
import AppKit
import Combine
import Darwin
import OortLibrary
import NxnativeAdapter
import os

enum AppData {
    static var supportRoot = URL(fileURLWithPath: "/unused")
    static var rejectPreparation = false
    static var movedProfile: AppDataProfile?
    static var preferences: UserDefaults { UserDefaults(suiteName: supportRoot.appendingPathComponent("fixture-prefs").path)! }
    static var profile: AppDataProfile { movedProfile ?? .init(home: supportRoot, isDevelopment: false) }
    static func prepare(contents: DevelopmentProfileImporter.Contents) throws {
        if rejectPreparation { throw CocoaError(.fileReadNoPermission) }
        if let movedProfile {
            let old = movedProfile.legacySupportRoot
            _ = try LibraryMove(from: old, to: supportRoot).prepare(preferences: { [:] }, savePreferences: { _ in })
            try LibraryPathRepair(from: old, to: supportRoot).prepare(checks: DevelopmentProfileImporter.portingChecks,
                preferences: { [:] }, savePreferences: { _ in })
        }
    }
}
struct NSRunningApplication {
    let processIdentifier: pid_t
    static func runningApplications(withBundleIdentifier _: String) -> [Self] { [] }
}
struct AppSettingsStore {}
final class AppViewModel {
    var alertMessage: String?
    var libraryMoveNotice: String?
    func queueLibraryMoveNotice(_ message: String) { libraryMoveNotice = message }
}
final class AppShellState {
    let catalog: CatalogDocument
    let viewModel = AppViewModel()
    init(settings: AppSettingsStore, catalog: CatalogDocument, repository: CatalogRepository) {
        self.catalog = catalog
    }
}
// ACTUAL_COORDINATOR

@main struct Check {
    /// Says what the start did instead, so that a failure seen once on a CI machine can be read.
    @MainActor static func expect(_ expected: Bool, _ what: String, _ startup: DevelopmentStartup, line: UInt = #line) {
        precondition(expected, """
            \(what). Got shell: \(startup.shell != nil), failure: \(startup.failure ?? "none"), \
            notice: \(String(describing: startup.downgradeNotice)), conflict: \(startup.legacyConflict != nil), \
            recovery: \(startup.recovery != nil), working: \(startup.working)
            """, line: line)
    }
    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        AppData.supportRoot = root
        switch CommandLine.arguments.dropFirst(2).first {
        case "copied":
            let profile = AppDataProfile(home: root, isDevelopment: false)
            AppData.movedProfile = profile
            AppData.supportRoot = profile.supportRoot
            let old = profile.legacySupportRoot
            let staging = old.appendingPathComponent("Temp/fixture/Waiting.app")
            let final = root.appendingPathComponent("Fixture.app")
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            var game = PortedGame(name: "Fixture", url: final, platform: .macApp, sizeBytes: 0, modificationDate: .now)
            game.pendingInstall = PendingInstall(tempApp: staging, finalApp: final,
                record: BuildRecord(logPath: "", outputPath: final.path), toolchain: .init())
            let catalog = try CatalogRepository(store: CatalogStore(directory: old)).updateNXNativeGames { $0 = [game] }
            let journal = old.appendingPathComponent("catalog-removal-pending.json")
            try Data("{}".utf8).write(to: journal)
            let startup = DevelopmentStartup { _, _ in .ready }
            await startup.prepare()
            precondition(startup.failure == nil && startup.shell?.catalog.games.first?.nxnativeGame?.pendingInstall == nil)
            let notice = startup.shell?.viewModel.libraryMoveNotice ?? ""
            precondition(notice.contains("A removal started by") && notice.contains("A game installation started by"), notice)
            precondition(FileManager.default.fileExists(atPath: staging.path))
            let kept = try CatalogStore.decode(Data(contentsOf: old.appendingPathComponent("catalog.json")))
            precondition(kept == catalog && FileManager.default.fileExists(atPath: journal.path))
            print("The shell opens and reports both previous-library operations without taking ownership of them.")
            return
        case "concurrency":
            _ = try CatalogStore(directory: root).loadOrMigrate()
            try Data("fixture".utf8).write(to: root.appendingPathComponent("settings.json"))
            var first: DevelopmentStartup? = DevelopmentStartup()
            await first?.prepare()
            precondition(first?.downgradeNotice == .copy([]))
            let second = DevelopmentStartup()
            await second.prepare()
            expect(second.failure != nil && second.shell == nil && second.downgradeNotice == nil,
                   "another copy cannot advance even while the first waits for approval", second)
            first = nil
            await second.prepare()
            expect(second.downgradeNotice == .copy([]), "the second copy advances once the first is gone", second)
            await second.prepare(acceptingDowngradeWarning: true)
            expect(second.shell != nil, "the second copy opens once the notice is accepted", second)
            let third = DevelopmentStartup()
            await third.prepare()
            expect(third.failure != nil && third.shell == nil, "the lease outlives checkpoint publication", third)
            print("Profile lease holds through the notice and after opening the shell.")
            return
        case "other-copy":
            let startup = DevelopmentStartup()
            await startup.prepare()
            let message = L10n.text("Close the other Arcane copy, then try again. Your original library has not been changed.",
                                    context: AppLocale(language: .automatic, region: nil))
            expect(startup.shell == nil && startup.failure == message, "another process that holds the profile is named", startup)
            print("A profile held by another process asks to close that copy.")
            return
        case "disk-full":
            let startup = DevelopmentStartup { _, _ in
                throw CocoaError(.fileWriteUnknown, userInfo: [NSUnderlyingErrorKey: POSIXError(.ENOSPC)])
            }
            await startup.prepare()
            precondition(String(describing: startup.downgradeNotice).contains("diskFull"),
                         "a wrapped ENOSPC should say the disk is full")
            await startup.continueWithoutCopy()
            precondition(startup.shell != nil)
            print("Wrapped ENOSPC has a distinct notice and does not block startup.")
            return
        case "slow":
            do {
                let fast = DevelopmentStartup { _, _ in .ready }
                await fast.prepare()
                precondition(!fast.showCopyProgress)
            }
            let slow = DevelopmentStartup { _, _ in
                Thread.sleep(forTimeInterval: 1.6)
                return .ready
            }
            let task = Task { await slow.prepare() }
            try await Task.sleep(for: .milliseconds(250))
            precondition(!slow.showCopyProgress, "do not flash progress for a short copy")
            try await Task.sleep(for: .milliseconds(950))
            precondition(slow.showCopyProgress, "show progress after one second")
            await task.value
            precondition(!slow.showCopyProgress && slow.shell != nil)
            print("Progress appears after a second, then clears.")
            return
        default: break
        }
        let store = CatalogStore(directory: root)
        var mixed = try store.loadOrMigrate()
        mixed.games.append(.init(steam: SteamCatalogGame(appID: 42, name: "Fixture")))
        mixed = try store.save(mixed, expectedRevision: mixed.revision)
        let legacy = root.appendingPathComponent("library.json")
        // Older app creates a legacy library after an initially empty migration.
        try Data("older-app bytes".utf8).write(to: legacy)

        // A start that is over frees the profile at once. The copy-progress timer it cancelled used to keep it, and
        // its lease, until the timer's turn came: on a busy machine the next start then found the profile taken.
        weak var over: DevelopmentStartup?
        do {
            let startup = DevelopmentStartup { _, _ in .warning([]) }
            await startup.prepare()
            expect(startup.downgradeNotice == .copy([]), "the start stops at the notice", startup)
            over = startup
        }
        precondition(over == nil, "a start that is over still holds the profile lease")

        do {
            let startup = DevelopmentStartup()
            await startup.prepare()
            expect(startup.shell == nil && startup.downgradeNotice == .copy([]) && startup.failure == nil,
                   "the first start warns before it writes", startup)
            expect(startup.recovery == nil && startup.legacyConflict == nil, "the warning comes before any repair", startup)
            await startup.prepare(acceptingDowngradeWarning: true)
            expect(startup.shell == nil && startup.failure != nil, "the older app's library stops the start", startup)
            expect(startup.legacyConflict != nil && startup.recovery == nil && !startup.working,
                   "the older app's library offers to keep the current one", startup)
            await startup.keepCurrentLibrary()
            expect(startup.shell?.catalog.games == mixed.games, "keeping the current library opens it unchanged", startup)
            expect(startup.failure == nil && startup.legacyConflict == nil && !startup.working,
                   "keeping the current library clears the conflict", startup)
        }
        let unchangedLegacy = try Data(contentsOf: legacy)
        precondition(unchangedLegacy == Data("older-app bytes".utf8))

        try Data("second edit".utf8).write(to: legacy)
        do {
            let stale = DevelopmentStartup()
            await stale.prepare()
            expect(stale.legacyConflict != nil && stale.shell == nil, "a second edit by the older app is a new conflict", stale)
            try Data("third edit".utf8).write(to: legacy)
            await stale.keepCurrentLibrary()
            expect(stale.shell == nil && stale.legacyConflict == nil && !stale.working && stale.failure != nil,
                   "a choice made before the third edit is refused", stale)
            await stale.prepare()
            expect(stale.legacyConflict != nil, "the third edit is offered again", stale)
            await stale.keepCurrentLibrary()
            expect(stale.shell?.catalog.games == mixed.games, "the new choice opens the library unchanged", stale)
        }
        do {
            let healthy = DevelopmentStartup()
            await healthy.prepare()
            expect(healthy.shell != nil && healthy.legacyConflict == nil && healthy.recovery == nil,
                   "the next start opens the library with nothing to ask", healthy)
        }

        AppData.rejectPreparation = true
        do {
            let blocked = DevelopmentStartup()
            await blocked.prepare()
            expect(blocked.shell == nil && blocked.failure != nil && !blocked.working, "an unreadable profile stops the start", blocked)
            expect(blocked.legacyConflict == nil && blocked.recovery == nil, "an unreadable profile offers no repair", blocked)
            AppData.rejectPreparation = false
            await blocked.prepare()
            expect(blocked.shell != nil && blocked.failure == nil, "Retry opens a profile that can be read again", blocked)
        }

        let checkpoint = root.appendingPathComponent("DowngradeProtection/checkpoint.plist")
        let verified = try Data(contentsOf: checkpoint)
        try Data("damaged checkpoint".utf8).write(to: checkpoint)
        do {
            let withoutCopy = DevelopmentStartup()
            await withoutCopy.prepare()
            expect(withoutCopy.shell == nil && withoutCopy.failure == nil && withoutCopy.downgradeNotice == .failed,
                   "a damaged copy stops the start", withoutCopy)
            expect(withoutCopy.recovery == nil && withoutCopy.legacyConflict == nil, "a damaged copy offers no repair", withoutCopy)
            await withoutCopy.prepare()
            expect(withoutCopy.downgradeNotice == .failed, "Retry does not hide a damaged copy", withoutCopy)
            await withoutCopy.continueWithoutCopy()
            expect(withoutCopy.shell != nil && withoutCopy.downgradeNotice == nil, "the player can open without a copy", withoutCopy)
        }
        let unchanged = try Data(contentsOf: checkpoint)
        precondition(unchanged == Data("damaged checkpoint".utf8))

        let nextStart = DevelopmentStartup()
        await nextStart.prepare()
        expect(nextStart.shell == nil && nextStart.downgradeNotice == .failed, "Skipping is only in memory", nextStart)
        try verified.write(to: checkpoint)
        await nextStart.prepare()
        expect(nextStart.shell != nil && nextStart.downgradeNotice == nil, "the repaired copy lets the start through", nextStart)
        print("Actual startup recovery checks passed: one-time warning, legacy conflict, retry, and skip for one start only.")
    }
}
'''.replace('// ACTUAL_COORDINATOR', coordinator)

with tempfile.TemporaryDirectory(prefix='catalog-startup-recovery-') as folder:
    scratch = Path(folder)
    swift = scratch / 'check.swift'
    swift.write_text(host)
    executable = scratch / 'check'
    package_name = re.search(r'"SWIFT_PACKAGE_NAME"\s*:\s*"([^"]+)"', (ROOT / '.build/manifest.pif').read_text())[1]
    subprocess.run(['xcrun', 'swiftc', '-j', '4', '-parse-as-library', '-package-name', package_name, '-I', str(BIN), str(swift),
                    *probe_start.core(BIN),
                    '-o', str(executable)], cwd=ROOT, check=True)
    home = scratch / 'home'
    home.mkdir()
    env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home), PACKAGE_RESOURCE_BUNDLE_PATH=str(BIN))
    mode = sys.argv[1:]
    if mode != ['other-copy']:
        subprocess.run([str(executable), str(scratch / 'profile'), *mode], check=True, env=env)
    if mode in ([], ['other-copy']):
        # This process is the other copy: it holds the same lease while the coordinator starts.
        held = scratch / 'held'
        held.mkdir()
        lease = os.open(held, os.O_RDONLY)
        fcntl.flock(lease, fcntl.LOCK_EX | fcntl.LOCK_NB)
        subprocess.run([str(executable), str(held), 'other-copy'], check=True, env=env)
        os.close(lease)
