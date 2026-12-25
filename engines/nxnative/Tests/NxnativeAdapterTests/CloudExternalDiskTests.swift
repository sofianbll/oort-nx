import Darwin
import Foundation
import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

/// Downloads to a disk of another format: small disk images, mounted without a Finder window.
final class CloudExternalDiskTests: XCTestCase {
    private let title = "0100E65002BB8000"
    private let fm = FileManager.default

    func testAnExFATDiskReceivesAnAppWithItsFrameworkLinks() async throws {
        let f = try await fixture()
        let disk = try disk("ExFAT", megabytes: 64)
        let app = disk.appendingPathComponent("Fixture.app")
        let game = CloudArchiveGame(titleID: title, locations: [.app: app])
        try await f.service.restore(.app, for: game, onlyIfMissing: true)
        try assertIntact(app, data: f.data)
        XCTAssertEqual(try hiddenDownloads(in: disk), [], "Nothing hidden stays once the app is in place")
        let latest = try await f.service.latest(titleID: title)
        let copies = try await f.service.copyStatuses(game, manifest: .success(latest))
        XCTAssertEqual(copies[.app]?.state, .synchronized, "The copy on the disk is the one in the cloud")
    }

    func testAPublicationNeverReplacesWhatAppearedAtTheDestination() async throws {
        for format in ["ExFAT", "HFS+J", "APFS"] {
            let f = try await fixture()
            let disk = try disk(format, megabytes: 64)
            let file = disk.appendingPathComponent("Fixture.app")
            let game = CloudArchiveGame(titleID: title, locations: [.app: file])
            do {
                try await f.service.restore(.app, for: game, onlyIfMissing: true, beforeMutation: {
                    try Data("mine".utf8).write(to: file)
                })
                XCTFail("\(format): a file that appeared meanwhile must stop the publication")
            } catch {}
            XCTAssertEqual(try Data(contentsOf: file), Data("mine".utf8), format)

            try fm.removeItem(at: file)
            do {
                try await f.service.restore(.app, for: game, onlyIfMissing: true, beforeMutation: {
                    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
                    try Data("mine".utf8).write(to: file.appendingPathComponent("kept"))
                })
                XCTFail("\(format): a folder with content that appeared meanwhile must stop the publication")
            } catch {}
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: file.path).filter { !$0.hasPrefix("._") }, ["kept"], format)
        }
    }

    func testANetworkCutResumesAnAppOnAnExFATDisk() async throws {
        let f = try await fixture()
        let disk = try disk("ExFAT", megabytes: 64)
        let app = disk.appendingPathComponent("Fixture.app")
        let game = CloudArchiveGame(titleID: title, locations: [.app: app])
        let asked = OSAllocatedList()
        let service = f.service(copy: { paths, result, destination in
            asked.append(paths)
            guard asked.count == 1 else { return result }
            // The connection drops before the large file arrives.
            try FileManager.default.removeItem(at: destination.appendingPathComponent("Contents/Resources/data.bin"))
            return CommandResult(status: 1, stdout: "", stderr: "connection reset by peer")
        })
        do {
            try await service.restore(.app, for: game, onlyIfMissing: true)
            XCTFail("The first transfer is cut")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .offline) }
        XCTAssertFalse(fm.fileExists(atPath: app.path), "An incomplete app is never published")
        XCTAssertFalse(try hiddenDownloads(in: disk).isEmpty, "What was received waits for the next try")
        try await service.restore(.app, for: game, onlyIfMissing: true)
        XCTAssertEqual(asked.all.last, ["Contents/Resources/data.bin"], "Only the missing file is asked again")
        try assertIntact(app, data: f.data)
    }

    func testANetworkCutKeepsTheCacheFilesReceivedOnAnExFATDisk() async throws {
        let f = try await fixture()
        let folder = "\(title)_build"
        let source = f.root.appendingPathComponent("source/\(folder)")
        try fm.createDirectory(at: source, withIntermediateDirectories: false)
        for name in ["first.bin", "second.bin"] { try Data(name.utf8).write(to: source.appendingPathComponent(name)) }
        _ = try await f.service.upload(.init(titleID: title, locations: [.cache: source]), kinds: [.cache], progress: nil)
        let cache = try disk("ExFAT", megabytes: 64).appendingPathComponent(folder)
        let game = CloudArchiveGame(titleID: title, locations: [.cache: cache])
        let service = f.service(copy: { _, _, destination in
            try FileManager.default.removeItem(at: destination.appendingPathComponent("second.bin"))
            return CommandResult(status: 1, stdout: "", stderr: "connection reset by peer")
        })
        do {
            try await service.restore(.cache, for: game, onlyIfMissing: true)
            XCTFail("The transfer is cut")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .offline) }
        XCTAssertEqual(try Data(contentsOf: cache.appendingPathComponent("first.bin")), Data("first.bin".utf8))
        try await f.service.restore(.cache, for: game, onlyIfMissing: true)
        XCTAssertEqual(try Data(contentsOf: cache.appendingPathComponent("second.bin")), Data("second.bin".utf8))
    }

    func testAStopAfterAssemblyOnAnExFATDiskKeepsEveryFileReceived() async throws {
        let f = try await fixture()
        let disk = try disk("ExFAT", megabytes: 64)
        let app = disk.appendingPathComponent("Fixture.app")
        let game = CloudArchiveGame(titleID: title, locations: [.app: app])
        let asked = OSAllocatedList()
        let service = f.service(copy: { paths, result, _ in asked.append(paths); return result })
        do {
            // Stopped between the assembly and the publication, as a quit or a power cut would.
            try await service.restore(.app, for: game, onlyIfMissing: true, beforeMutation: { throw CancellationError() })
            XCTFail("Stopped")
        } catch is CancellationError {}
        XCTAssertFalse(fm.fileExists(atPath: app.path))
        let transfers = asked.count
        try await service.restore(.app, for: game, onlyIfMissing: true)
        XCTAssertEqual(asked.count, transfers, "Nothing is downloaded again")
        try assertIntact(app, data: f.data)
        XCTAssertEqual(try hiddenDownloads(in: disk), [])
    }

    func testAJournalThatCannotBeWrittenKeepsWhatWasReceived() async throws {
        let f = try await fixture()
        let disk = try disk("ExFAT", megabytes: 96)
        let app = disk.appendingPathComponent("Fixture.app")
        let game = CloudArchiveGame(titleID: title, locations: [.app: app])
        let asked = OSAllocatedList()
        let service = f.service(copy: { paths, result, _ in asked.append(paths); return result })
        // A folder in the journal's place: it cannot be written, as on a disk that just filled up.
        @Sendable func blockTheJournal() throws {
            for name in try FileManager.default.contentsOfDirectory(atPath: disk.path)
            where name.hasPrefix(".arcane-cloud-") && !name.hasPrefix(".arcane-cloud-files-") {
                try FileManager.default.createDirectory(
                    at: disk.appendingPathComponent("\(name)/replace-recovery.json"), withIntermediateDirectories: true)
            }
        }
        for data in [f.data, Data(repeating: 7, count: 4096)] {
            let replacing = data != f.data
            if replacing { _ = try await f.publishUpdate() }
            do {
                try await service.restore(.app, for: game, onlyIfMissing: !replacing, beforeMutation: blockTheJournal)
                XCTFail("The journal cannot be written")
            } catch {}
            if replacing { try assertIntact(app, data: f.data) } else { XCTAssertFalse(fm.fileExists(atPath: app.path)) }
            let transfers = asked.count
            try await service.restore(.app, for: game, onlyIfMissing: !replacing)
            XCTAssertEqual(asked.count, transfers, "Nothing is downloaded again")
            try assertIntact(app, data: data)
        }
    }

    func testAGameFileThatAppearsOnAnExFATDiskIsNeverReplaced() async throws {
        guard let rclone = RcloneStorageBackend.findExecutable() else { throw XCTSkip("rclone is not installed") }
        let root = fm.temporaryDirectory.appendingPathComponent("OortSources-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let folder = "Fixture [\(title)]"
        let remote = root.appendingPathComponent("Sources/\(folder)")
        try fm.createDirectory(at: remote, withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("rclone.conf"))
        try Data("cloud".utf8).write(to: remote.appendingPathComponent("Game.nsp"))
        let backend = RcloneStorageBackend(remote: ":local:", root: root.appendingPathComponent("Games").path,
                                           executable: rclone, config: root.appendingPathComponent("rclone.conf"))
        let service = CloudGameSources(backend: backend, root: root.appendingPathComponent("Sources").path,
                                       allowsIndependentRoot: true) { _ in XCTFail("No trash") }
        let disk = try disk("ExFAT", megabytes: 32)
        let games = disk.appendingPathComponent(folder)
        try fm.createDirectory(at: games, withIntermediateDirectories: false)
        let file = games.appendingPathComponent("Game.nsp")

        // It appears while the download is being checked.
        do {
            try await service.download(folderName: folder, files: [file], replacingBefore: nil, replacing: [],
                                       progress: { value in
                                           if value.isVerifying { try? Data("mine".utf8).write(to: file) }
                                       })
            XCTFail("A file that appeared meanwhile stops the download")
        } catch {}
        XCTAssertEqual(try Data(contentsOf: file), Data("mine".utf8))

        // It appears after that last look: the publication itself refuses it, an empty file too.
        let stage = games.appendingPathComponent(".arcane-sources-\(UUID().uuidString)")
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        let candidate = stage.appendingPathComponent("file")
        try Data("cloud".utf8).write(to: candidate)
        for mine in ["mine", ""] {
            try Data(mine.utf8).write(to: file)
            XCTAssertThrowsError(try CloudPublication.publish(candidate, at: file, replacing: false, stage: stage)) {
                XCTAssertEqual(($0 as? CloudPublication.Refused)?.code, EEXIST)
            }
            XCTAssertEqual(try Data(contentsOf: file), Data(mine.utf8))
            XCTAssertEqual(try Data(contentsOf: candidate), Data("cloud".utf8))
        }
    }

    func testAnExistingAppIsReplacedOnDisksWithoutSwapAndItsPreviousCopyKept() async throws {
        for format in ["HFS+J", "ExFAT"] {
            let f = try await fixture()
            let disk = try disk(format, megabytes: 96)
            let app = disk.appendingPathComponent("Fixture.app")
            let game = CloudArchiveGame(titleID: title, locations: [.app: app])
            try await f.service.restore(.app, for: game, onlyIfMissing: true)
            let second = try await f.publishUpdate()
            let previous = try await f.service.restore(.app, for: game, onlyIfMissing: false)
            try assertIntact(app, data: second)
            let kept = try XCTUnwrap(previous, format)
            XCTAssertEqual(try Data(contentsOf: kept.appendingPathComponent("Contents/Resources/data.bin")), f.data, format)
        }
    }

    func testAStopBetweenTheTwoRenamesIsRepairedAtTheNextLaunch() async throws {
        for format in ["HFS+J", "ExFAT"] {
            let f = try await fixture()
            let disk = try disk(format, megabytes: 96)
            let app = disk.appendingPathComponent("Fixture.app")
            let game = CloudArchiveGame(titleID: title, locations: [.app: app])
            try await f.service.restore(.app, for: game, onlyIfMissing: true)
            _ = try await f.publishUpdate()
            // Stops right between the two renames, as a quit, a power cut or an unplugged disk would.
            CloudPublication.oortProbeBetweenRenames.withLock { $0 = { _ in throw CancellationError() } }
            defer { CloudPublication.oortProbeBetweenRenames.withLock { $0 = nil } }
            do {
                try await f.service.restore(.app, for: game, onlyIfMissing: false)
                XCTFail("\(format): stopped")
            } catch {}
            CloudPublication.oortProbeBetweenRenames.withLock { $0 = nil }
            XCTAssertFalse(fm.fileExists(atPath: app.path), "\(format): no app at its place yet")

            CloudGameArchive.recoverInterruptedReplacements(in: [disk])
            try assertIntact(app, data: f.data)
            CloudGameArchive.recoverInterruptedReplacements(in: [disk])
            try assertIntact(app, data: f.data)
        }
    }

    func testAStopAfterTheSecondRenameGivesThePreviousAppItsNameAtTheNextLaunch() async throws {
        for format in ["HFS+J", "ExFAT"] {
            let f = try await fixture()
            let disk = try disk(format, megabytes: 96)
            let app = disk.appendingPathComponent("Fixture.app")
            let game = CloudArchiveGame(titleID: title, locations: [.app: app])
            try await f.service.restore(.app, for: game, onlyIfMissing: true)
            let second = try await f.publishUpdate()
            // Stops once the new app is in its place, before the previous one has its final name.
            CloudPublication.oortProbeBetweenRenames.withLock {
                $0 = { _ in if FileManager.default.fileExists(atPath: app.path) { throw CancellationError() } }
            }
            defer { CloudPublication.oortProbeBetweenRenames.withLock { $0 = nil } }
            do {
                try await f.service.restore(.app, for: game, onlyIfMissing: false)
                XCTFail("\(format): stopped")
            } catch {}
            CloudPublication.oortProbeBetweenRenames.withLock { $0 = nil }
            try assertIntact(app, data: second)
            let name = try XCTUnwrap(hiddenDownloads(in: disk).first { !$0.hasPrefix(".arcane-cloud-files-") }, format)
            let stage = disk.appendingPathComponent(name)
            let journal = stage.appendingPathComponent("replace-recovery.json")
            let written = try Data(contentsOf: journal)
            func assertRepaired() throws {
                CloudGameArchive.recoverInterruptedReplacements(in: [disk])
                try assertIntact(app, data: second)
                try assertIntact(stage.appendingPathComponent("Fixture.app"), data: f.data)
                XCTAssertEqual(try visibleNames(in: stage), ["Fixture.app"], format)
            }
            XCTAssertEqual(try visibleNames(in: stage), ["previous", "replace-recovery.json"], format)
            try assertRepaired()
            try assertRepaired()
            // Stopped one step later: the name is given, the journal still there.
            try written.write(to: journal)
            try assertRepaired()
        }
    }

    func testAStopAfterTheSecondRenameKeepsThePreviousGameFile() throws {
        let disk = try disk("ExFAT", megabytes: 32)
        let file = disk.appendingPathComponent("Game.nsp")
        let stage = disk.appendingPathComponent(".arcane-sources-\(UUID().uuidString)")
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        try Data("first".utf8).write(to: file)
        let candidate = stage.appendingPathComponent("file")
        try Data("second".utf8).write(to: candidate)
        CloudPublication.oortProbeBetweenRenames.withLock {
            $0 = { _ in if FileManager.default.fileExists(atPath: file.path) { throw CancellationError() } }
        }
        defer { CloudPublication.oortProbeBetweenRenames.withLock { $0 = nil } }
        XCTAssertThrowsError(try CloudPublication.publish(candidate, at: file, replacing: true, stage: stage))
        CloudGameArchive.recoverInterruptedReplacements(in: [disk])
        XCTAssertEqual(try Data(contentsOf: file), Data("second".utf8))
        XCTAssertEqual(try visibleNames(in: stage), ["file"], "The same name as after a finished replacement")
        XCTAssertEqual(try Data(contentsOf: candidate), Data("first".utf8))
    }

    func testARepairNeverReplacesADownloadWithThePreviousCopy() throws {
        // Stopped between the two renames, then the player put another file at its place.
        let disk = try disk("ExFAT", megabytes: 32)
        let file = disk.appendingPathComponent("Game.nsp")
        let stage = disk.appendingPathComponent(".arcane-sources-\(UUID().uuidString)")
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        try Data(#"{"name":"Game.nsp","incoming":"file"}"#.utf8).write(to: stage.appendingPathComponent("replace-recovery.json"))
        let copies = [file: "mine", stage.appendingPathComponent("file"): "second", stage.appendingPathComponent("previous"): "first"]
        for (url, text) in copies { try Data(text.utf8).write(to: url) }
        CloudGameArchive.recoverInterruptedReplacements(in: [disk])
        for (url, text) in copies { XCTAssertEqual(try Data(contentsOf: url), Data(text.utf8)) }
    }

    func testAnEmptyNameTakenBeforeAStopIsFreedAtTheNextLaunch() async throws {
        let disk = try disk("ExFAT", megabytes: 32)
        let app = disk.appendingPathComponent("Fixture.app")
        let stage = disk.appendingPathComponent(".arcane-cloud-\(UUID().uuidString)")
        for folder in [app, stage] { try fm.createDirectory(at: folder, withIntermediateDirectories: false) }
        try Data(#"{"name":"Fixture.app","incoming":"Fixture.app"}"#.utf8).write(to: stage.appendingPathComponent("replace-recovery.json"))
        CloudGameArchive.recoverInterruptedReplacements(in: [disk])
        XCTAssertFalse(fm.fileExists(atPath: app.path), "The empty folder Oort had taken is not left as an app")
        XCTAssertEqual(try hiddenDownloads(in: disk), [])
    }

    func testGameFilesArriveAndAreReplacedOnDisksWithoutExclusiveRenames() async throws {
        guard let rclone = RcloneStorageBackend.findExecutable() else { throw XCTSkip("rclone is not installed") }
        for format in ["ExFAT", "HFS+J"] {
            let root = fm.temporaryDirectory.appendingPathComponent("OortSources-\(UUID().uuidString)")
            addTeardownBlock { try? FileManager.default.removeItem(at: root) }
            let folder = "Fixture [\(title)]"
            let remote = root.appendingPathComponent("Sources/\(folder)")
            try fm.createDirectory(at: remote, withIntermediateDirectories: true)
            try Data().write(to: root.appendingPathComponent("rclone.conf"))
            try Data("first".utf8).write(to: remote.appendingPathComponent("Game.nsp"))
            let backend = RcloneStorageBackend(remote: ":local:", root: root.appendingPathComponent("Games").path,
                                               executable: rclone, config: root.appendingPathComponent("rclone.conf"))
            let service = CloudGameSources(backend: backend, root: root.appendingPathComponent("Sources").path,
                                           allowsIndependentRoot: true) { _ in XCTFail("No trash") }
            let games = try disk(format, megabytes: 32).appendingPathComponent(folder)
            try fm.createDirectory(at: games, withIntermediateDirectories: false)
            let file = games.appendingPathComponent("Game.nsp")

            // Its name alone does not prove the package: it is inspected under its extension before it arrives.
            let inspected = OSAllocatedList()
            try await service.download(folderName: folder, files: [file], replacingBefore: nil, replacing: [],
                                       expectedSources: [GameFileItem(url: file, kind: .base, titleId: title, sizeBytes: 5)],
                                       verifySources: { url, _ in
                                           inspected.append([url.pathExtension, try String(contentsOf: url, encoding: .utf8)])
                                           return true
                                       }, progress: nil)
            XCTAssertEqual(inspected.all, [["nsp", "first"]], format)
            XCTAssertEqual(try Data(contentsOf: file), Data("first".utf8), format)

            try Data("second, longer".utf8).write(to: remote.appendingPathComponent("Game.nsp"))
            try await service.download(folderName: folder, files: [file], replacingBefore: Date().addingTimeInterval(60),
                                       replacing: [file], progress: nil)
            XCTAssertEqual(try Data(contentsOf: file), Data("second, longer".utf8), format)
            let names = try fm.contentsOfDirectory(atPath: games.path)
            XCTAssertEqual(names.filter { !$0.hasPrefix(".") }, ["Game.nsp"], format)
            // As on APFS, the previous copy stays in the hidden folder of its replacement.
            let kept = names.filter { $0.hasPrefix(".arcane-sources-") }
                .compactMap { try? Data(contentsOf: games.appendingPathComponent("\($0)/file")) }
            XCTAssertEqual(kept, [Data("first".utf8)], format)
        }
    }

    func testAPartialFileLeftByAKillDoesNotCountAgainstFreeSpace() async throws {
        let f = try await fixture(dataBytes: 20 * 1024 * 1024)
        let disk = try disk("HFS+J", megabytes: 48)
        let app = disk.appendingPathComponent("Fixture.app")
        let game = CloudArchiveGame(titleID: title, locations: [.app: app])
        let latest = try await f.service.latest(titleID: title)
        let tree = try XCTUnwrap(latest?.artifacts.first?.files)
        let destination = disk.resolvingSymlinksInPath().appendingPathComponent("Fixture.app")
        let token = CloudArchiveInventory.fingerprintKey(destination, kind: .app, portable: true)
        let resume = disk.appendingPathComponent(".arcane-cloud-files-\(token)-\(try CloudArtifactFiles.digest(tree.entries))")
        let resources = resume.appendingPathComponent("Contents/Resources")
        try fm.createDirectory(at: resources, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let required = try XCTUnwrap(CloudGameArchive.requiredBytes(
            bytes: tree.entries.reduce(0) { $0 + $1.size }, entries: tree.entries.count))
        let free = try freeBytes(disk)
        XCTAssertGreaterThan(free, required, "The disk fits the app when it is empty")
        // What rclone leaves when it is killed: <name>.<8 hex>.partial, holding room on the disk.
        try fill(resources.appendingPathComponent("data.bin.0123abcd.partial"), bytes: free - required / 2)
        try await f.service.restore(.app, for: game, onlyIfMissing: true)
        try assertIntact(app, data: f.data)
    }

    func testAFileBeingCheckedAfterItsLastByteIsNotStoppedAsIdle() async throws {
        let line = statistics(bytes: 1000, active: (1000, 1000))
        let result = try await run(lines: line, for: 4, idleAfter: 1.5,
                                   activity: RcloneStorageBackend.transferActivity(verificationBytesPerSecond: 100))
        XCTAssertEqual(result.status, 0)
    }

    func testAStalledTransferIsStillStopped() async throws {
        let line = statistics(bytes: 500, active: (500, 1000))
        do {
            _ = try await run(lines: line, for: 8, idleAfter: 1.5,
                              activity: RcloneStorageBackend.transferActivity(verificationBytesPerSecond: 100))
            XCTFail("No byte moves: the transfer is idle")
        } catch is CommandDeadline {}
    }

    func testACheckThatOutlastsItsFileSizeIsStillStopped() async throws {
        let line = statistics(bytes: 1000, active: (1000, 1000))
        do {
            _ = try await run(lines: line, for: 8, idleAfter: 1.5,
                              activity: RcloneStorageBackend.transferActivity(verificationBytesPerSecond: 1000))
            XCTFail("1000 bytes at 1000 bytes a second are checked in 1 s, not 8")
        } catch is CommandDeadline {}
    }

    // MARK: - Fixtures

    private func statistics(bytes: Int, active: (Int, Int)) -> String {
        #"{"msg":"","stats":{"bytes":\#(bytes),"totalBytes":1000,"checks":0,"transfers":0,"#
            + #""transferring":[{"bytes":\#(active.0),"size":\#(active.1),"speed":1}]}}"#
    }

    private func run(lines: String, for seconds: Int, idleAfter: Double,
                     activity: @escaping @Sendable (String) -> [Int64]?) async throws -> CommandResult {
        let script = "i=0; while [ $i -lt \(seconds * 4) ]; do echo '\(lines)' >&2; sleep 0.25; i=$((i+1)); done"
        return try await SystemCommandRunner().runCancellable(URL(fileURLWithPath: "/bin/sh"), ["-c", script],
                                                              environment: [:], seconds: idleAfter, activity: activity)
    }

    private struct Fixture {
        let root: URL
        let source: URL
        let backend: RcloneStorageBackend
        let rclone: URL
        let data: Data
        let title: String

        var service: CloudGameArchive { archive(backend) }

        private func archive(_ backend: RcloneStorageBackend) -> CloudGameArchive {
            let trash = root.appendingPathComponent("trash")
            return CloudGameArchive(backend: backend, trash: {
                try FileManager.default.moveItem(at: $0, to: trash.appendingPathComponent(UUID().uuidString))
            })
        }

        /// The real rclone; `copy` sees what each download asked for and may answer in its place.
        func service(copy: @escaping @Sendable ([String], CommandResult, URL) throws -> CommandResult) -> CloudGameArchive {
            archive(RcloneStorageBackend(remote: ":local:", root: root.appendingPathComponent("remote").path, executable: rclone,
                                         config: root.appendingPathComponent("rclone.conf")) { tool, arguments, _ in
                var arguments = arguments
                if let flag = arguments.firstIndex(of: "--password-command") { arguments.removeSubrange(flag...flag + 1) }
                var paths: [String] = []
                if arguments.first == "copy", let list = arguments.firstIndex(of: "--files-from-raw") {
                    paths = try String(contentsOfFile: arguments[list + 1], encoding: .utf8)
                        .split(separator: "\n").map(String.init)
                }
                let result = try await SystemCommandRunner().runCancellable(tool, arguments, environment: [:])
                guard arguments.first == "copy" else { return result }
                let to = arguments[2].replacingOccurrences(of: ":local,links=true:", with: "")
                return try copy(paths, result, URL(fileURLWithPath: to))
            })
        }

        /// A new build of the app, published over the first one.
        func publishUpdate() async throws -> Data {
            let data = Data(repeating: 7, count: 4096)
            try data.write(to: source.appendingPathComponent("Contents/Resources/data.bin"))
            try Self.sign(source)
            _ = try await service.upload(.init(titleID: title, locations: [.app: source]), kinds: [.app], progress: nil)
            return data
        }

        static func sign(_ app: URL) throws {
            for target in [app.appendingPathComponent("Contents/Frameworks/Core.framework"), app] {
                try CloudExternalDiskTests.tool("/usr/bin/codesign", ["--force", "--sign", "-", target.path])
            }
        }
    }

    private func fixture(dataBytes: Int = 1024 * 1024) async throws -> Fixture {
        guard let rclone = RcloneStorageBackend.findExecutable() else { throw XCTSkip("rclone is not installed") }
        let root = fm.temporaryDirectory.appendingPathComponent("OortExternalDisk-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("source/Fixture.app")
        let framework = app.appendingPathComponent("Contents/Frameworks/Core.framework")
        let version = framework.appendingPathComponent("Versions/A")
        for folder in [app.appendingPathComponent("Contents/MacOS"), app.appendingPathComponent("Contents/Resources"),
                       version.appendingPathComponent("Resources"), root.appendingPathComponent("remote"),
                       root.appendingPathComponent("trash")] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        func plist(_ values: [String: String], to url: URL) throws {
            try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0).write(to: url)
        }
        try plist(["CFBundleIdentifier": "org.arcane.tests.disk", "CFBundleExecutable": "Fixture",
                   "CFBundlePackageType": "APPL", "DMTitleID": title],
                  to: app.appendingPathComponent("Contents/Info.plist"))
        try plist(["CFBundleIdentifier": "org.arcane.tests.core", "CFBundleExecutable": "Core",
                   "CFBundlePackageType": "FMWK"], to: version.appendingPathComponent("Resources/Info.plist"))
        try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: app.appendingPathComponent("Contents/MacOS/Fixture"))
        try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: version.appendingPathComponent("Core"))
        try fm.createSymbolicLink(atPath: framework.appendingPathComponent("Versions/Current").path, withDestinationPath: "A")
        for name in ["Core", "Resources"] {
            try fm.createSymbolicLink(atPath: framework.appendingPathComponent(name).path,
                                      withDestinationPath: "Versions/Current/\(name)")
        }
        var random = SystemRandomNumberGenerator()
        let data = Data((0..<dataBytes / 8).flatMap { _ in withUnsafeBytes(of: random.next()) { Array($0) } })
        try data.write(to: app.appendingPathComponent("Contents/Resources/data.bin"))
        try Fixture.sign(app)
        try Data().write(to: root.appendingPathComponent("rclone.conf"))
        let backend = RcloneStorageBackend(remote: ":local:", root: root.appendingPathComponent("remote").path,
                                           executable: rclone, config: root.appendingPathComponent("rclone.conf"))
        let fixture = Fixture(root: root, source: app, backend: backend, rclone: rclone, data: data, title: title)
        _ = try await fixture.service.upload(.init(titleID: title, locations: [.app: app]), kinds: [.app], progress: nil)
        return fixture
    }

    private func disk(_ format: String, megabytes: Int) throws -> URL {
        let root = fm.temporaryDirectory.appendingPathComponent("OortDisk-\(UUID().uuidString)")
        let image = root.appendingPathComponent("disk.dmg"), mount = root.appendingPathComponent("mount")
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        try Self.tool("/usr/bin/hdiutil", ["create", "-quiet", "-size", "\(megabytes)m", "-fs", format,
                                           "-volname", "OortDisk", image.path])
        try Self.tool("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-noautoopen",
                                           "-mountpoint", mount.path, image.path])
        addTeardownBlock {
            try? Self.tool("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path])
            try? FileManager.default.removeItem(at: root)
        }
        return mount
    }

    private static func tool(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
    }

    private func assertIntact(_ app: URL, data: Data, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertNoThrow(try Self.tool("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]),
                         "Signature", file: file, line: line)
        XCTAssertNoThrow(try Self.tool(app.appendingPathComponent("Contents/MacOS/Fixture").path, []),
                         "The binary runs", file: file, line: line)
        let framework = app.appendingPathComponent("Contents/Frameworks/Core.framework")
        for (name, target) in [("Versions/Current", "A"), ("Core", "Versions/Current/Core"),
                               ("Resources", "Versions/Current/Resources")] {
            XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: framework.appendingPathComponent(name).path), target,
                           file: file, line: line)
        }
        XCTAssertEqual(try Data(contentsOf: app.appendingPathComponent("Contents/Resources/data.bin")), data,
                       file: file, line: line)
    }

    private func hiddenDownloads(in disk: URL) throws -> [String] {
        try fm.contentsOfDirectory(atPath: disk.path).filter { $0.hasPrefix(".arcane-cloud-") }
    }

    /// Without the `._` files that macOS adds on exFAT.
    private func visibleNames(in folder: URL) throws -> [String] {
        try fm.contentsOfDirectory(atPath: folder.path).filter { !$0.hasPrefix(".") }.sorted()
    }

    private func freeBytes(_ disk: URL) throws -> Int64 {
        try XCTUnwrap((fm.attributesOfFileSystem(forPath: disk.path)[.systemFreeSize] as? NSNumber)?.int64Value)
    }

    private func fill(_ file: URL, bytes: Int64) throws {
        XCTAssertTrue(fm.createFile(atPath: file.path, contents: nil))
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        let block = Data(repeating: 1, count: 1 << 20)
        var left = bytes
        while left > 0 {
            try handle.write(contentsOf: block.prefix(Int(min(left, Int64(block.count)))))
            left -= Int64(block.count)
        }
    }
}

private final class OSAllocatedList: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [[String]] = []
    func append(_ value: [String]) { lock.withLock { values.append(value) } }
    var all: [[String]] { lock.withLock { values } }
    var count: Int { all.count }
}
