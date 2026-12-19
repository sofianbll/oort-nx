import Foundation
import XCTest
@testable import OortLibrary

final class RcloneStorageBackendTests: XCTestCase {
    func testLocalSourcePublicationDoesNotReplaceACompetingWriter() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        let input = root.appendingPathComponent("input")
        let published = root.appendingPathComponent("published")
        let original = Data("a".utf8), competing = Data("other".utf8)
        try original.write(to: input)
        let md5 = "0cc175b9c0f1b6a831c399e269772661"
        let backend = RcloneStorageBackend(remote: ":local:", root: root.path) { _, args, _ in
            switch args[0] {
            case "lsjson":
                let output = args[1].contains("/.arcane-upload/")
                    ? #"{"Name":"fixture","Path":"fixture","Size":1,"Hashes":{"md5":"\#(md5)"}}"# : "null"
                return .init(status: 0, stdout: output, stderr: "")
            case "copyto":
                let staged = try XCTUnwrap(OortSystem.absoluteFilePath(String(args[2].dropFirst(":local:".count))))
                try files.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
                try original.write(to: staged)
                try competing.write(to: published, options: .withoutOverwriting)
                return .init(status: 0, stdout: "", stderr: "")
            case "deletefile":
                let staged = try XCTUnwrap(OortSystem.absoluteFilePath(String(args[1].dropFirst(":local:".count))))
                try files.removeItem(at: staged)
                return .init(status: 0, stdout: "", stderr: "")
            default:
                throw StorageBackendError.invalidConfiguration
            }
        }
        await assertError(.alreadyExists) {
            try await backend.putSource(input, as: .init(key: .init("published"), size: 1, hashes: ["md5": md5]), progress: nil)
        }
        XCTAssertEqual(try Data(contentsOf: published), competing)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: root.appendingPathComponent(".arcane-upload").path), [])
    }

    func testSavedDriveScopeRejectsAccountAndHomonymousFolderReplacement() async throws {
        actor Drive {
            var account = "accountA", folder = "folderA"
            var reads = 0
            func replace(account: String, folder: String) { self.account = account; self.folder = folder }
            func run(_ args: [String]) -> CommandResult {
                switch args[0] {
                case "about":
                    return .init(status: 0, stdout: "{}", stderr: #"{"level":"debug","msg":"'root_folder_id = \#(account)' - save this in the config to speed up startup"}"#)
                case "lsjson" where args[1] == "fixture:" && args.contains("--dirs-only") &&
                    !args.contains(where: { $0.hasPrefix("--drive-root-folder-id=") }):
                    return .init(status: 0, stdout: #"[{"Name":"Games","IsDir":true,"ID":"\#(folder)"}]"#, stderr: "")
                case "lsjson":
                    reads += 1
                    XCTAssertEqual(args[1], "fixture:GameFiles")
                    XCTAssertTrue(args.contains("--drive-root-folder-id=folderA"))
                    return .init(status: 0, stdout: #"[{"Path":"sample","Name":"sample","Size":-1,"IsDir":true}]"#, stderr: "")
                default:
                    XCTFail("Unexpected command: \(args)")
                    return .init(status: 1, stdout: "", stderr: "")
                }
            }
        }
        let drive = Drive()
        let backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in await drive.run(args) }
        let scope = try await backend.resolveScope(reference: nil)
        let persisted = try JSONDecoder().decode(CloudDriveScope.self, from: JSONEncoder().encode(scope))
        let previouslyApproved = backend.scoped(persisted)
        let actual = try await previouslyApproved.directoryEntries(in: "GameFiles")
        XCTAssertEqual(actual.map(\.name), ["sample"])
        for (account, folder) in [("accountB", "folderA"), ("accountA", "folderB")] {
            await drive.replace(account: account, folder: folder)
            do {
                _ = try await previouslyApproved.directoryEntries(in: "GameFiles")
                XCTFail("The old scope must refuse content reads")
            } catch { XCTAssertEqual(error as? CloudLibraryFailure, .scopeChanged) }
        }
        let reads = await drive.reads
        XCTAssertEqual(reads, 1)
    }

    func testReferenceCommandsUseOnlyTheConfiguredDriveAndExactFolderID() async throws {
        let id = "Reference_ID-1"
        let scopedFlags = ["--drive-shared-with-me=false", "--drive-starred-only=false", "--drive-skip-shortcuts",
                           "--drive-auth-owner-only=false", "--drive-trashed-only=false", "--drive-root-folder-id=\(id)"]
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: empty) }
        let backend = RcloneStorageBackend(remote: "fixture", root: "Games", readsConfiguration: true) { _, args, environment in
            if args.first == "listremotes" {
                XCTAssertEqual(Array(args.prefix(2)), ["listremotes", "--json"])
                return .init(status: 0, stdout: #"[{"name":"fixture","type":"drive","source":"file"}]"#, stderr: "")
            }
            for flag in scopedFlags { XCTAssertTrue(args.contains(flag), "\(args)") }
            XCTAssertEqual(environment["RCLONE_CONFIG_FIXTURE_AUTH_OWNER_ONLY"], "false")
            XCTAssertEqual(environment["RCLONE_CONFIG_FIXTURE_TRASHED_ONLY"], "false")
            XCTAssertFalse(args.contains("--drive-shared-with-me"))
            switch args.first {
            case "lsjson":
                XCTAssertEqual(args[1], "fixture:GameFiles")
                return .init(status: 0, stdout: #"[{"Path":"sample","Name":"sample","Size":-1,"IsDir":true}]"#, stderr: "")
            case "copy":
                XCTAssertEqual(Array(args.prefix(3)), ["copy", "fixture:GameFiles", empty.path])
                return .init(status: 0, stdout: "", stderr: "")
            default:
                XCTFail("Unexpected command: \(args)")
                throw StorageBackendError.invalidConfiguration
            }
        }
        let reference = try XCTUnwrap(backend.reference(folderID: id))
        let directories = try await reference.directoryEntries(in: "GameFiles")
        XCTAssertEqual(directories.map(\.name), ["sample"])
        try await reference.downloadFiles(["sample"], from: .init("GameFiles"), to: empty, progress: nil)
    }

    func testNonDriveReferenceIsRefusedBeforeAnyRemoteCommand() async throws {
        let backend = RcloneStorageBackend(remote: "fixture", root: "Games", readsConfiguration: true) { _, args, _ in
            if args.first == "listremotes" {
                return .init(status: 0, stdout: #"[{"name":"fixture","type":"alias","source":"file"}]"#, stderr: "")
            }
            XCTFail("The backend has not been verified: \(args)")
            throw StorageBackendError.invalidConfiguration
        }
        let reference = try XCTUnwrap(backend.reference(folderID: "Reference_ID-1"))
        do {
            _ = try await reference.rootDirectories()
            XCTFail("An alias is not a plain Drive backend")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .requiresDrive) }
    }

    func testReferenceRateLimitIsNotAFolderMissing() async throws {
        var backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, _, _ in
            .init(status: 3, stdout: "[]", stderr: "googleapi: Error 403: rateLimitExceeded")
        }
        backend.rateLimitPause = { _ in }
        let reference = try XCTUnwrap(backend.reference(folderID: "Reference_ID-1"))
        do {
            _ = try await reference.rootDirectories()
            XCTFail("A failed listing must not become an empty library")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .rateLimitedAfterRetries) }
    }

    func testSourceListingUsesOnlyMetadataAndNeverTurnsErrorsIntoEmptyFolders() async throws {
        let root = "fixture:Chosen/Subfolder"
        let backend = RcloneStorageBackend(remote: "fixture", root: "Chosen") { _, args, _ in
            XCTAssertEqual(Array(args.prefix(4)), ["lsjson", root, "--no-modtime", "--no-mimetype"])
            XCTAssertTrue(args.contains("--drive-skip-shortcuts"))
            XCTAssertTrue(args.contains("--drive-auth-owner-only=false"))
            XCTAssertTrue(args.contains("--drive-trashed-only=false"))
            XCTAssertFalse(args.contains("--hash"))
            XCTAssertFalse(args.contains("--recursive"))
            return .init(status: 1, stdout: "[]", stderr: "connection reset")
        }
        do {
            _ = try await backend.directoryEntries(in: "Subfolder")
            XCTFail("An error with an empty JSON payload is not a successful listing")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .offline) }
        for path in ["../Other", "/Other", "Subfolder//Other", ":Other"] {
            do {
                _ = try await backend.directoryEntries(in: path)
                XCTFail("Unexpected listing outside the selected path: \(path)")
            } catch { XCTAssertEqual(error as? StorageBackendError, .invalidKey) }
        }
        let statOffline = RcloneStorageBackend(remote: "fixture", root: "Chosen") { _, args, _ in
            XCTAssertEqual(Array(args.prefix(2)), ["lsjson", root])
            XCTAssertFalse(args.contains("--hash"))
            return args.contains("--stat")
                ? .init(status: 1, stdout: #"{"IsDir":true}"#, stderr: "connection reset")
                : .init(status: 0, stdout: "[]", stderr: "")
        }
        do {
            _ = try await statOffline.directoryEntries(in: "Subfolder")
            XCTFail("An empty response needs a successful directory stat")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .offline) }
    }

    // A successful CLI exit must not hide that some folders in the player's cloud library are missing from the result.
    func testSuccessfulCLIListingWithIncompleteWarningIsRejected() async {
        let backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
            XCTAssertEqual(Array(args.prefix(2)), ["lsjson", "fixture:Games"])
            return .init(status: 0, stdout: #"[{"Path":"A","Name":"A","Size":-1,"IsDir":true}]"#,
                         stderr: "search result INCOMPLETE")
        }
        await assertError(.invalidResponse) { _ = try await backend.rootDirectories() }
    }

    func testLocalDiskFullIsNotOfflineOrDriveQuota() async throws {
        let destination = FileManager.default.temporaryDirectory
        let volume = try destination.resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName
        for failure in [
            NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteOutOfSpace.rawValue),
            POSIXError(.ENOSPC) as NSError,
            NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteUnknown.rawValue,
                    userInfo: [NSUnderlyingErrorKey: POSIXError(.ENOSPC)]),
            nil
        ] {
            let backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, _, _ in
                if let failure { throw failure }
                return .init(status: 1, stdout: "", stderr: "write fixture: no space left on device")
            }
            do {
                try await backend.downloadFiles(["one"], from: .init("Title"), to: destination, progress: nil)
                XCTFail("A full local disk cannot complete the download")
            } catch {
                XCTAssertEqual((error as? CloudLibraryFailure)?.action, .freeMacStorage)
                if let volume, !volume.isEmpty {
                    XCTAssertEqual(error as? CloudLibraryFailure, .volumeFull(volume))
                    XCTAssertTrue(error.localizedDescription.contains(volume), error.localizedDescription)
                } else if case .volumeFull(let name)? = error as? CloudLibraryFailure {
                    // Some filesystems only report the name on an ancestor, not on the destination.
                    XCTAssertFalse(name.isEmpty)
                    XCTAssertTrue(error.localizedDescription.contains(name), error.localizedDescription)
                } else {
                    XCTAssertEqual(error as? CloudLibraryFailure, .macFull)
                }
            }
        }
        XCTAssertEqual(CloudLibraryFailure.rclone("403 storageQuotaExceeded", status: 1), .quotaFull)
        XCTAssertEqual(CloudLibraryFailure.rclone("connection reset", status: 1), .offline)
    }

    func testGoogleRateLimitIsNotUnavailableOrFullAndLogsOnlyItsCode() {
        // Forms seen in rclone's Drive output (Google "Resolve errors"; rclone forum reports).
        let limited: [(String, String)] = [
            ("googleapi: Error 403: User rate limit exceeded., userRateLimitExceeded", "userRateLimitExceeded"),
            ("googleapi: Error 403: Rate Limit Exceeded, rateLimitExceeded", "rateLimitExceeded"),
            ("googleapi: Error 403: Quota exceeded for quota metric 'Queries' and limit 'Queries per minute' of service "
             + "'drive.googleapis.com' ... \"reason\": \"RATE_LIMIT_EXCEEDED\"", "rateLimitExceeded"),
            ("googleapi: Error 429: Rate Limit Exceeded, rateLimitExceeded", "rateLimitExceeded"),
            ("Error 429: too many requests", "429"),
            ("HTTP status code: 429 Too Many Requests", "429"),
            (#"{"error": {"code": 429, "message": "x"}}"#, "429"),
        ]
        for (output, code) in limited {
            var journal: [String] = []
            XCTAssertEqual(CloudLibraryFailure.rclone(output, status: 1, log: { journal.append($0) }), .rateLimited, output)
            XCTAssertEqual(journal, [code], output)
        }
        XCTAssertEqual(CloudLibraryFailure.rateLimited.action, .retry)
        XCTAssertEqual(CloudLibraryFailure.rateLimited.messageKey,
                       "Google Drive is limiting access for now. Try again in a few minutes.")
        XCTAssertFalse(CloudLibraryFailure.rateLimited.offersLog)
        XCTAssertEqual(CloudLibraryFailure.rateLimitedAfterRetries.action, .retry)
        XCTAssertFalse(CloudLibraryFailure.rateLimitedAfterRetries.offersLog)
        // A refused quota or a plain 403 keeps its own meaning; nothing is logged.
        let others: [(String, CloudLibraryFailure)] = [
            ("googleapi: Error 403: storageQuotaExceeded", .quotaFull),
            ("googleapi: Error 403: forbidden", .unavailable),
            ("googleapi: Error 403: dailyLimitExceeded", .unavailable),
            ("googleapi: Error 403: downloadQuotaExceeded", .unavailable),
        ]
        for (output, failure) in others {
            var journal: [String] = []
            XCTAssertEqual(CloudLibraryFailure.rclone(output, status: 1, log: { journal.append($0) }), failure, output)
            XCTAssertTrue(journal.isEmpty, output)
        }
        // The journal gets the code and never the rest of the output, which can hold an OAuth token.
        var journal: [String] = []
        _ = CloudLibraryFailure.rclone(#"Error 403: userRateLimitExceeded token=ya29.fake-secret {"refresh_token":"fake-refresh"}"#,
                                       status: 1, log: { journal.append($0) })
        XCTAssertEqual(journal, ["userRateLimitExceeded"])
        XCTAssertFalse(journal.joined().contains("fake"))
    }

    private actor Calls {
        var commands = 0
        var pauses: [TimeInterval] = []
        func command() -> Int { commands += 1; return commands }
        func pause(_ seconds: TimeInterval) { pauses.append(seconds) }
    }

    func testARateLimitIsRetriedAfterGrowingPausesThenSucceeds() async throws {
        let calls = Calls()
        var backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
            guard args.first == "lsjson" else { return .init(status: 0, stdout: "", stderr: "") }
            return await calls.command() <= 2
                ? .init(status: 1, stdout: "", stderr: "googleapi: Error 403: User Rate Limit Exceeded, userRateLimitExceeded")
                : .init(status: 0, stdout: #"[{"Path":"A","Name":"A","Size":-1,"IsDir":true}]"#, stderr: "")
        }
        backend.rateLimitPause = { await calls.pause($0) }
        let found = try await backend.atRoot("Games").rootDirectories()
        XCTAssertEqual(found, ["A"])
        let pauses = await calls.pauses
        XCTAssertEqual(pauses.count, 2)
        XCTAssertTrue(pauses[0] >= 2 && pauses[0] < 3 && pauses[1] >= 4 && pauses[1] < 5, "\(pauses)")
        let commands = await calls.commands
        XCTAssertEqual(commands, 3)
    }

    func testARateLimitThatLastsGivesUpAfterTheBoundedAttempts() async throws {
        let calls = Calls()
        var backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
            guard args.first == "lsjson" else { return .init(status: 0, stdout: "", stderr: "") }
            _ = await calls.command()
            return .init(status: 1, stdout: "", stderr: "googleapi: Error 429: Rate Limit Exceeded, rateLimitExceeded")
        }
        backend.rateLimitPause = { await calls.pause($0) }
        do {
            _ = try await backend.rootDirectories()
            XCTFail("A lasting rate limit must reach the caller")
        } catch {
            // The caller learns that Oort already retried: it schedules one more try and says so (F5, 0.6.4).
            XCTAssertEqual(error as? CloudLibraryFailure, .rateLimitedAfterRetries)
        }
        let pauses = await calls.pauses, commands = await calls.commands
        XCTAssertEqual(pauses.count, CloudLibraryFailure.rateLimitAttempts)
        XCTAssertEqual(commands, CloudLibraryFailure.rateLimitAttempts + 1)
    }

    func testAWriteToDriveIsNotRepeatedAfterARateLimit() async throws {
        let calls = Calls()
        var backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
            guard args.first == "deletefile" else { return .init(status: 0, stdout: "", stderr: "") }
            _ = await calls.command()
            return .init(status: 1, stdout: "", stderr: "googleapi: Error 403: User Rate Limit Exceeded, userRateLimitExceeded")
        }
        backend.rateLimitPause = { await calls.pause($0) }
        do { try await backend.delete(StorageObjectKey("fixture/entry")); XCTFail("must fail") }
        catch { XCTAssertEqual(error as? CloudLibraryFailure, .rateLimited) }
        let pauses = await calls.pauses, commands = await calls.commands
        XCTAssertEqual(pauses, [], "Google may have applied the write before refusing")
        XCTAssertEqual(commands, 1)
    }

    // A bulk upload may already have written files when Drive rate-limits it; replay can create duplicates.
    func testRateLimitedCopyToDriveIsNeverRetried() async throws {
        let calls = Calls()
        let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: local) } // ignored: best-effort fixture cleanup
        try Data([1]).write(to: local.appendingPathComponent("payload"))
        var backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
            XCTAssertEqual(Array(args.prefix(3)), ["copy", ":local,links=true:" + local.path, "fixture:Games/Title"])
            _ = await calls.command()
            return .init(status: 1, stdout: "", stderr: "googleapi: Error 429: Rate Limit Exceeded, rateLimitExceeded")
        }
        backend.rateLimitPause = { await calls.pause($0) }
        do {
            try await backend.copyFiles(["payload"], from: local, to: .init("Title"), reusing: nil, progress: nil)
            XCTFail("Drive refused the upload")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .rateLimited) }
        let pauses = await calls.pauses, commands = await calls.commands
        XCTAssertEqual(pauses, [])
        XCTAssertEqual(commands, 1)
    }

    // A single-object upload may already have reached Drive staging when the server refuses it.
    func testRateLimitedSingleObjectUploadIsNeverRetried() async throws {
        let calls = Calls()
        let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: local) } // ignored: best-effort fixture cleanup
        try Data("a".utf8).write(to: local)
        let object = StorageObject(key: .init("manifest"), size: 1,
                                   hashes: ["sha256": "ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb"])
        var backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
            switch args.first {
            case "lsjson":
                XCTAssertEqual(Array(args.prefix(3)), ["lsjson", "fixture:Games/manifest", "--stat"])
                return .init(status: 0, stdout: "null", stderr: "")
            case "copyto":
                XCTAssertEqual(args[1], local.path)
                XCTAssertTrue(args[2].hasPrefix("fixture:Games/.arcane-upload/"))
                _ = await calls.command()
                return .init(status: 1, stdout: "", stderr: "googleapi: Error 429: Rate Limit Exceeded, rateLimitExceeded")
            case "deletefile":
                XCTAssertTrue(args[1].hasPrefix("fixture:Games/.arcane-upload/"))
                return .init(status: 0, stdout: "", stderr: "")
            default:
                XCTFail("Unexpected command: \(args.prefix(3))")
                throw StorageBackendError.invalidConfiguration
            }
        }
        backend.rateLimitPause = { await calls.pause($0) }
        do {
            try await backend.put(local, as: object)
            XCTFail("Drive refused the upload")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .rateLimited) }
        let pauses = await calls.pauses, commands = await calls.commands
        XCTAssertEqual(pauses, [])
        XCTAssertEqual(commands, 1)
    }

    func testOtherFailuresAreNotRetried() async throws {
        let calls = Calls()
        var backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
            guard args.first == "lsjson" else { return .init(status: 0, stdout: "", stderr: "") }
            _ = await calls.command()
            return .init(status: 1, stdout: "", stderr: "googleapi: Error 403: Forbidden")
        }
        backend.rateLimitPause = { await calls.pause($0) }
        do { _ = try await backend.rootDirectories(); XCTFail("must fail") }
        catch { XCTAssertEqual(error as? CloudLibraryFailure, .unavailable) }
        let pauses = await calls.pauses, commands = await calls.commands
        XCTAssertEqual(pauses, [])
        XCTAssertEqual(commands, 1)
    }

    func testRateLimitDelaysGrowAreCappedAndBounded() {
        let none = (0..<CloudLibraryFailure.rateLimitAttempts).map { CloudLibraryFailure.rateLimitDelay(attempt: $0, jitter: 0) }
        XCTAssertEqual(none, [2, 4, 8, 16])
        let capped = CloudLibraryFailure.rateLimitDelay(attempt: 3, base: 10, cap: 25, jitter: 0)
        XCTAssertEqual(capped, 25)
        XCTAssertEqual(CloudLibraryFailure.rateLimitDelay(attempt: 0, jitter: 0.5), 2.5)
        XCTAssertNil(CloudLibraryFailure.rateLimitDelay(attempt: CloudLibraryFailure.rateLimitAttempts, jitter: 0))
        XCTAssertNil(CloudLibraryFailure.rateLimitDelay(attempt: -1, jitter: 0))
        XCTAssertEqual(CloudLibraryFailure.rateLimitDelay(attempt: 1, jitter: 7), 4 + 1, "jitter is at most one second")
    }

    func testDriveReferenceValidatesLinksAndRejectsRemoteWrites() async throws {
        let id = "1Reference_0123-456"
        XCTAssertEqual(CloudLibraryPreference.referenceFolderID(" \(id)\n"), id)
        XCTAssertEqual(CloudLibraryPreference.referenceFolderID("https://drive.google.com/drive/folders/\(id)/?usp=sharing"), id)
        for invalid in ["", " \n", "root", "appDataFolder", "-flag", "a/b", "https://drive.google.com/file/d/\(id)",
                        "https://drive.google.com.evil.test/drive/folders/\(id)",
                        "https://someone@drive.google.com/drive/folders/\(id)",
                        "https://drive.google.com/drive/folders/\(id)%2Fother"] {
            XCTAssertNil(CloudLibraryPreference.referenceFolderID(invalid), invalid)
        }
        let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: local) }
        actor DriveSpy {
            private(set) var calls: [[String]] = []
            func record(_ args: [String]) { calls.append(args) }
        }
        let drive = DriveSpy()
        let personal = RcloneStorageBackend(remote: "fixture", root: "Games", readsConfiguration: true) { _, args, _ in
            await drive.record(args)
            if args.first == "listremotes" {
                return .init(status: 0, stdout: #"[{"name":"fixture","type":"drive","source":"file"}]"#, stderr: "")
            }
            if args.contains("--drive-root-folder-id=\(id)") {
                XCTAssertEqual(args[1], args[0] == "copy" ? "fixture:Title" : "fixture:")
                XCTAssertTrue(args.contains("--drive-shared-with-me=false"))
                XCTAssertTrue(args.contains("--drive-skip-shortcuts"))
                XCTAssertTrue(["copy", "lsjson"].contains(args[0]), "Reference command: \(args[0])")
                if args[0] == "copy" { XCTAssertEqual(args[2], ":local,links=true:" + local.path) }
            } else { XCTAssertEqual(Array(args.prefix(2)), ["deletefile", "fixture:Games/test"]) }
            return .init(status: 0, stdout: #"[{"Name":"Games","Path":"Games","Size":0}]"#, stderr: "")
        }
        let reference = try XCTUnwrap(personal.reference(folderID: id))
        let folders = try await reference.rootDirectories()
        XCTAssertEqual(folders, ["Games"])
        let file = local.appendingPathComponent("one")
        try Data("a".utf8).write(to: file)
        let key = StorageObjectKey("test")
        let object = StorageObject(key: key, size: 1, hashes: [
            "md5": "0cc175b9c0f1b6a831c399e269772661",
            "sha256": "ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb",
        ])
        try await reference.downloadFiles(["one"], from: .init("Title"), to: local, decodeLinks: true, progress: nil)
        let reads = await drive.calls
        XCTAssertEqual(reads.compactMap(\.first), ["listremotes", "lsjson", "listremotes", "copy"])
        for send: () async throws -> Void in [
            { try await reference.delete(key) },
            { try await reference.atRoot("GameFiles").copyFiles(["one"], from: local, to: key, reusing: nil, progress: nil) },
            { try await reference.put(file, as: object, progress: nil) },
            { try await reference.putSource(file, as: object, progress: nil) },
        ] {
            do { try await send(); XCTFail("Reference accepted a mutation") }
            catch { XCTAssertEqual(error as? StorageBackendError, .invalidConfiguration) }
        }
        let afterRefusals = await drive.calls
        XCTAssertEqual(afterRefusals, reads)
        try await personal.delete(key)
        let afterPersonalDelete = await drive.calls
        XCTAssertEqual(afterPersonalDelete.dropFirst(reads.count).compactMap(\.first), ["listremotes", "deletefile"])
    }

    // Restoring a cloud archive must not create links before their targets are checked.
    func testDecodeLinksRejectsSidecarsBeforeLaunchingRclone() async throws {
        let calls = Calls()
        let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: local) } // ignored: best-effort fixture cleanup
        let backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
            XCTAssertEqual(Array(args.prefix(3)), ["copy", "fixture:Games/Title", ":local,links=true:" + local.path])
            _ = await calls.command()
            return .init(status: 0, stdout: "", stderr: "")
        }
        for sidecar in ["entry.rclonelink", "entry.RCLONELINK"] {
            await assertError(.invalidKey) {
                try await backend.downloadFiles(["payload", sidecar], from: .init("Title"), to: local,
                                                decodeLinks: true, progress: nil)
            }
        }
        let refused = await calls.commands
        XCTAssertEqual(refused, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: local.path), [])
        try await backend.downloadFiles(["payload"], from: .init("Title"), to: local, decodeLinks: true, progress: nil)
        let accepted = await calls.commands
        XCTAssertEqual(accepted, 1)
    }

    // Restoring multiple cloud files must not hand rclone a path that leaves the selected destination.
    func testBulkDownloadRejectsTraversalInFileList() async throws {
        let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: local) } // ignored: best-effort fixture cleanup
        let backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, _, _ in
            XCTFail("An invalid file list must not launch rclone")
            return .init(status: 0, stdout: "", stderr: "")
        }
        await assertError(.invalidKey) {
            try await backend.downloadFiles(["payload", "../outside"], from: .init("Title"), to: local, progress: nil)
        }
    }

    func testPrefixListingDistinguishesMissingFromEmptyDirectoryWithoutLaunchingRclone() async throws {
        let empty = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
            .init(status: 0, stdout: args.contains("--stat") ? #"{"IsDir":true}"# : "[]", stderr: "")
        }
        let prefix = StorageObjectKey("0000000000000001/manifests")
        let entries = try await empty.list(in: prefix)
        XCTAssertTrue(entries.isEmpty)
        for status: Int32 in [0, 3] {
            let missing = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
                .init(status: status, stdout: args.contains("--stat") ? "null" : "[]", stderr: "directory not found")
            }
            do {
                _ = try await missing.list(in: prefix)
                XCTFail("A missing prefix cannot produce an empty listing")
            } catch {
                XCTAssertEqual(error as? CloudLibraryFailure, .folderMissing)
            }
        }
    }

    func testExecutableResolutionNeverUsesBundleAndPrefersExplicitThenSystemAndAbsolutePath() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let bundle = root.appendingPathComponent("Fixture.app")
        let name = OortSystem.managedRcloneName
        let helper = bundle.appendingPathComponent("Contents/Helpers/\(name)")
        let custom = root.appendingPathComponent("custom/\(name)")
        let system = root.appendingPathComponent("system/\(name)")
        let path = root.appendingPathComponent("path/\(name)")
        for file in [helper, custom, system, path] {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try NativeFileFixture.makeExecutable(at: file)
        }
        func find(_ preferred: URL? = nil) -> URL? {
            RcloneStorageBackend.findExecutable(preferred: preferred,
                path: ".\(OortSystem.commandPathSeparator)\(path.deletingLastPathComponent().path)",
                systemDirectories: [system.deletingLastPathComponent().path])
        }
        XCTAssertEqual(find(custom)?.path, custom.path)
        XCTAssertEqual(find()?.path, system.path)
        XCTAssertNil(find(helper.deletingLastPathComponent()))
        try FileManager.default.removeItem(at: system)
        XCTAssertEqual(find()?.path, path.path)
    }

    func testProgressParsesStderrStatsWithNullableETAAndFractionalSpeed() throws {
        let line = #"{"level":"notice","msg":"Transferred","stats":{"bytes":270000000,"totalBytes":645000000,"speed":3100000.25,"eta":121,"transferring":[{"name":"fixture"}]}}"#
        let progress = try XCTUnwrap(RcloneStorageBackend.transferProgress(from: line))
        XCTAssertEqual(progress.bytesTransferred, 270_000_000)
        XCTAssertEqual(progress.totalBytes, 645_000_000)
        XCTAssertEqual(progress.bytesPerSecond, 3_100_000.25)
        XCTAssertEqual(progress.etaSeconds, 121)
        XCTAssertEqual(RcloneStorageBackend.transferProgress(from: #"{"msg":"","stats":{"bytes":2,"totalBytes":9,"eta":null,"speed":0}}"#),
                       StorageProgress(bytesTransferred: 2, totalBytes: 9))
        XCTAssertEqual(RcloneStorageBackend.transferProgress(from: #"{"msg":"","stats":{"bytes":2,"totalBytes":8,"eta":null,"speed":0,"transferring":[{"speed":3}]}}"#),
                       StorageProgress(bytesTransferred: 2, totalBytes: 8, bytesPerSecond: 3, etaSeconds: 2))
        XCTAssertNil(RcloneStorageBackend.transferProgress(from: #"{"msg":"not a stats line"}"#))
    }
    func testObjectRoundTripAndTransferProgress() async throws {
        let fixture = try Fixture()
        let bytesSent = expectation(description: "rclone reports transferred bytes")
        bytesSent.assertForOverFulfill = false
        let before = try await fixture.backend.list()
        XCTAssertEqual(before, [])

        try await fixture.backend.put(fixture.source, as: fixture.object) { progress in
            if !progress.isVerifying, progress.bytesTransferred == 4, progress.totalBytes == 4 { bytesSent.fulfill() }
        }
        await fulfillment(of: [bytesSent], timeout: 2)

        let listed = try await fixture.backend.list()
        XCTAssertEqual(listed.map(\.key), [fixture.object.key])
        XCTAssertEqual(listed.first?.size, 4)
        XCTAssertEqual(listed.first?.hashes["sha256"], fixture.object.hashes["sha256"])
        try await fixture.backend.verify(fixture.object)
        try await fixture.backend.get(fixture.object.key, to: fixture.download)
        XCTAssertEqual(try Data(contentsOf: fixture.download), Data("abc\n".utf8))
        try await fixture.backend.delete(fixture.object.key)
        let after = try await fixture.backend.list()
        XCTAssertEqual(after, [])
    }

    func testRemoteControlReusesDaemonForMetadataAndManifestAndRestartsAfterKill() async throws {
        let fixture = try Fixture(recordCommands: true)
        let backend = fixture.backend
        XCTAssertNil(backend.control.processID)
        let key = StorageObjectKey("title/manifests/fixture.json")
        let manifest = fixture.remote.appendingPathComponent(key.value)
        try FileManager.default.createDirectory(at: manifest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("abc\n".utf8).write(to: manifest)
        async let all = backend.list()
        async let manifests = backend.list(in: StorageObjectKey("title/manifests"))
        let (objects, children) = try await (all, manifests)
        XCTAssertEqual(objects.map(\.key), [key])
        XCTAssertEqual(children.map(\.key), [key])
        let pid = try XCTUnwrap(backend.control.processID)
        try await backend.verify(try XCTUnwrap(objects.first))
        try FileManager.default.createDirectory(at: fixture.remote.appendingPathComponent("empty"),
                                                withIntermediateDirectories: false)
        let empty = try await backend.list(in: StorageObjectKey("empty"))
        XCTAssertEqual(empty, [])
        do {
            _ = try await backend.list(in: StorageObjectKey("unknown"))
            XCTFail("A missing directory must not look empty")
        } catch {
            XCTAssertEqual(error as? CloudLibraryFailure, .folderMissing)
        }
        try await backend.get(key, to: fixture.download)
        XCTAssertEqual(try Data(contentsOf: fixture.download), Data("abc\n".utf8))
        XCTAssertEqual(backend.control.processID, pid)
        XCTAssertEqual(try fixture.commands(), ["rcd"])

        XCTAssertTrue(NativeProcessFixture.terminate(pid))
        try await waitForExit { backend.control.processID == nil }
        let afterKill = try await backend.list()
        XCTAssertEqual(afterKill, objects)
        let replacement = try XCTUnwrap(backend.control.processID)
        XCTAssertNotEqual(replacement, pid)
        XCTAssertEqual(try fixture.commands(), ["rcd", "rcd"])
        backend.stopRemoteControl()
        try await waitForExit { NativeProcessFixture.ended(replacement) }
    }

    func testRemoteControlFallsBackWhenDaemonCannotStart() async throws {
        let fixture = try Fixture(recordCommands: true, failDaemon: true)
        let before = try await fixture.backend.list()
        XCTAssertEqual(before, [])
        try FileManager.default.createDirectory(at: fixture.remote.appendingPathComponent("empty"),
                                                withIntermediateDirectories: false)
        let empty = try await fixture.backend.list(in: StorageObjectKey("empty"))
        XCTAssertEqual(empty, [])
        XCTAssertEqual(try fixture.commands(), ["rcd", "lsjson", "lsjson", "lsjson", "lsjson"])
        do {
            _ = try await fixture.backend.list(in: StorageObjectKey("unknown"))
            XCTFail("A missing directory must not look empty in CLI fallback")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .folderMissing) }
    }

    /// Under load the real rclone 1.75.2 took 3.5 to 9.5 s to bind its socket (0.06 s idle). A live daemon
    /// that is still starting is not a failed one: falling back multiplies rclone processes on a busy Mac.
    func testRemoteControlWaitsForADaemonThatIsStillStarting() async throws {
        let fixture = try Fixture(recordCommands: true, daemonStartDelay: 2.5)
        let backend = fixture.backend
        defer { backend.stopRemoteControl() }
        let objects = try await backend.list()
        XCTAssertEqual(objects, [])
        XCTAssertNotNil(backend.control.processID)
        XCTAssertEqual(try fixture.commands(), ["rcd"])
    }

    /// The sweep of another launch (this process or another) runs while a daemon's folder is being created.
    /// It must never take that folder for an orphan: the daemon would lose it and Oort would back off for 30 s.
    func testOrphanSweepNeverTakesAFolderBeingCreated() throws {
        let fm = FileManager.default
        let temporary = fm.temporaryDirectory.appendingPathComponent("rc-sweep-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try fm.createDirectory(at: temporary, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: temporary) }
        final class Flag: @unchecked Sendable {
            private let lock = NSLock(); private var value = false
            var isSet: Bool { lock.withLock { value } }
            func set() { lock.withLock { value = true } }
        }
        let stop = Flag(), sweeping = DispatchGroup()
        DispatchQueue.global().async(group: sweeping) {
            while !stop.isSet { RcloneRemoteControl.reapOrphans(in: temporary) }
        }
        var lost = 0
        for _ in 0..<2_000 {
            guard let (folder, lease) = RcloneRemoteControl.sessionDirectory(in: temporary) else { lost += 1; continue }
            if !fm.fileExists(atPath: folder.path) { lost += 1 }
            _ = OortSystem.removeEmptyDirectory(folder)
            withExtendedLifetime(lease) {}
        }
        stop.set()
        sweeping.wait()
        XCTAssertEqual(lost, 0)
    }

    func testCancellingRemoteControlReadKeepsDaemonReusable() async throws {
        let fixture = try Fixture(recordCommands: true)
        let backend = fixture.backend
        _ = try await backend.list()
        let pid = try XCTUnwrap(backend.control.processID)
        XCTAssertTrue(NativeProcessFixture.pause(pid, paused: true))
        defer { _ = NativeProcessFixture.pause(pid, paused: false) }
        let request = Task { try await backend.list() }
        try await Task.sleep(nanoseconds: 150_000_000)
        request.cancel()
        do {
            _ = try await request.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        XCTAssertTrue(NativeProcessFixture.pause(pid, paused: false))
        _ = try await backend.list()
        XCTAssertEqual(backend.control.processID, pid)
        XCTAssertEqual(try fixture.commands(), ["rcd"])
    }

    func testRemovesOrphanByItsPrivateSocket() async throws {
        let fixture = try Fixture()
        let orphan = fixture.directory.appendingPathComponent("arcane-rc-Orphan")
        try FileManager.default.createDirectory(at: orphan, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let socket = orphan.appendingPathComponent("s").path
        // Keep this fixture's Unix path short enough on macOS.
        guard socket.utf8.count < 104 else { throw XCTSkip("fixture Unix socket path too long") }
        let daemon = Process()
        daemon.executableURL = try XCTUnwrap(RcloneStorageBackend.findExecutable())
        daemon.arguments = ["rcd", "--rc-addr", "unix://\(socket)", "--rc-no-auth", "--config", fixture.config.path]
        daemon.environment = [:]
        daemon.standardOutput = FileHandle.nullDevice
        daemon.standardError = FileHandle.nullDevice
        try daemon.run()
        defer { if daemon.isRunning { daemon.terminate() } }
        try await waitForExit { FileManager.default.fileExists(atPath: socket) }
        RcloneRemoteControl.reapOrphans(in: fixture.directory)
        try await waitForExit { !daemon.isRunning }
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
    }

    func testMissingObjectAndUnavailableBackendAreDistinct() async throws {
        let fixture = try Fixture()
        await assertError(.notFound) { try await fixture.backend.get(fixture.object.key, to: fixture.download) }
        await assertError(.notFound) { try await fixture.backend.verify(fixture.object) }
        await assertError(.notFound) { try await fixture.backend.delete(fixture.object.key) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.download.path))
        let unavailable = RcloneStorageBackend(remote: ":local:", root: fixture.remote.path,
                                               executable: fixture.remote.appendingPathComponent("no-rclone"),
                                               config: URL(fileURLWithPath: "/dev/null"))
        await assertError(.backendUnavailable) { _ = try await unavailable.list() }
        let missingRemote = RcloneStorageBackend(remote: "missing-fixture", root: "not-used",
                                                 config: URL(fileURLWithPath: "/dev/null"))
        do {
            _ = try await missingRemote.list()
            XCTFail("An unconfigured name is not a direct Drive connection")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .requiresDrive) }
    }

    func testHashMismatchDoesNotPublishAndExistingObjectsAreNotReplaced() async throws {
        let fixture = try Fixture()
        let wrong = StorageObject(key: fixture.object.key, size: fixture.object.size,
                                  hashes: ["sha256": String(repeating: "0", count: 64)])
        await assertError(.hashMismatch) { try await fixture.backend.put(fixture.source, as: wrong) }
        let afterMismatch = try await fixture.backend.list()
        XCTAssertEqual(afterMismatch, [])
        try fixture.assertStagingEmpty()

        try await fixture.backend.put(fixture.source, as: fixture.object)
        await assertError(.hashMismatch) { try await fixture.backend.verify(wrong) }
        await assertError(.alreadyExists) { try await fixture.backend.put(fixture.source, as: fixture.object) }
        try await fixture.backend.verify(fixture.object)
    }

    func testVerificationDownloadsSHA256EvenWhenRemoteMD5Matches() async throws {
        let fixture = try Fixture()
        let rclone = try XCTUnwrap(RcloneStorageBackend.findExecutable())
        let shim = fixture.directory.appendingPathComponent("md5-only")
        try Data("#!/bin/sh\nRCLONE_LOCAL_HASHES=md5 exec \(shellQuoted(rclone.path)) \"$@\"\n".utf8).write(to: shim)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: shim.path)
        let backend = RcloneStorageBackend(remote: ":local:", root: fixture.remote.path, executable: shim, config: fixture.config)
        let md5 = "0bee89b07a248e27c83fc3d5951213c1"
        let wrong = StorageObject(key: fixture.object.key, size: fixture.object.size,
                                  hashes: ["sha256": String(repeating: "0", count: 64), "md5": md5])
        try await backend.put(fixture.source, as: fixture.object)
        let listed = try await backend.list()
        XCTAssertEqual(listed.first?.hashes, ["md5": md5])
        try await backend.verify(fixture.object)
        await assertError(.hashMismatch) { try await backend.verify(wrong) }
    }

    func testFailedFinalVerificationDeletesOnlyAnObjectThisPutCreated() async throws {
        for concurrentWriter in [false, true] {
            let fixture = try Fixture()
            let binary = try XCTUnwrap(RcloneStorageBackend.findExecutable())
            let final = fixture.remote.appendingPathComponent(fixture.object.key.value)
            let shim = fixture.directory.appendingPathComponent("rclone-shim")
            // For the real local backend, corrupt the result of a fresh move or put a different
            // writer's file at the destination after the initial stat but before the move.
            let mutate = "printf 'bad\\n' > \"$target\""
            let script = """
                #!/bin/sh
                real=\(shellQuoted(binary.path))
                if [ "$1" = moveto ]; then
                    target=${3#:local:}
                    \(concurrentWriter ? "/bin/mkdir -p \"${target%/*}\" || exit 1\n    " + mutate : "")
                    "$real" "$@" || exit $?
                    \(concurrentWriter ? ":" : mutate)
                else
                    exec "$real" "$@"
                fi
                """
            try Data(script.utf8).write(to: shim)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: shim.path)
            let backend = RcloneStorageBackend(remote: ":local:", root: fixture.remote.path,
                                               executable: shim, config: fixture.config)
            await assertError(concurrentWriter ? .alreadyExists : .hashMismatch) {
                try await backend.put(fixture.source, as: fixture.object)
            }
            if concurrentWriter {
                XCTAssertEqual(try Data(contentsOf: final), Data("bad\n".utf8))
            } else {
                XCTAssertFalse(FileManager.default.fileExists(atPath: final.path))
            }
            try fixture.assertStagingEmpty()
        }
    }

    func testCancellationBeforePublicationCleansStaging() async throws {
        let fixture = try Fixture()
        let copying = expectation(description: "rclone sends progress before publishing")
        copying.assertForOverFulfill = false
        let resume = DispatchSemaphore(value: 0)
        defer { resume.signal() }
        final class Once: @unchecked Sendable { // allowed: the lock guards its only field
            private let lock = NSLock(); private var taken = false // allowed: guards `taken`
            func first() -> Bool { lock.withLock { let was = taken; taken = true; return !was } }
        }
        let held = Once()
        let transfer = Task {
            try await fixture.backend.put(fixture.source, as: fixture.object) { progress in
                // Only the first report is held, so a later one cannot stall the cancelled transfer for the whole guard.
                if progress.bytesTransferred > 0, held.first() {
                    copying.fulfill()
                    // Held until the test cancels; a timeout is a failure, never a silent publish.
                    if resume.wait(timeout: .now() + 30) == .timedOut { XCTFail("The test never released the transfer") }
                }
            }
        }
        await fulfillment(of: [copying], timeout: 25)
        let beforeCancel = try await fixture.backend.list()
        XCTAssertEqual(beforeCancel, [])
        let staging = fixture.remote.appendingPathComponent(".arcane-upload", isDirectory: true)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: staging.path).count, 1)
        transfer.cancel()
        resume.signal()
        do {
            try await transfer.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            let afterCancel = try await fixture.backend.list()
            XCTAssertEqual(afterCancel, [])
            try fixture.assertStagingEmpty()
        }
    }

    // Cancelling a download must not publish the staging file even if rclone reports success afterward.
    func testCancelledDownloadDoesNotPublishStagedFile() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) } // ignored: best-effort fixture cleanup
        let destination = root.appendingPathComponent("payload")
        let backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
            switch args.first {
            case "lsjson":
                return .init(status: 0, stdout: #"{"Path":"payload","Name":"payload","Size":3}"#, stderr: "")
            case "copyto":
                let staging = try XCTUnwrap(OortSystem.absoluteFilePath(args[2]))
                try Data([1]).write(to: staging)
                withUnsafeCurrentTask { $0?.cancel() }
                return .init(status: 0, stdout: "", stderr: "")
            default:
                XCTFail("Unexpected command: \(args.prefix(3))")
                throw StorageBackendError.invalidConfiguration
            }
        }
        let transfer = Task { try await backend.get(.init("payload"), to: destination) }
        do {
            try await transfer.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path), [])
    }

    func testRejectsTraversalAndRcloneConnectionStrings() async throws {
        let fixture = try Fixture()
        await assertError(.invalidKey) { try await fixture.backend.delete(StorageObjectKey("../fixture")) }
        try FileManager.default.createSymbolicLink(at: fixture.remote.appendingPathComponent("outside"),
                                                   withDestinationURL: fixture.directory)
        await assertError(.invalidKey) { try await fixture.backend.delete(StorageObjectKey("outside/fixture file")) }
        let inline = RcloneStorageBackend(remote: ":local,links:", root: fixture.remote.path,
                                          config: URL(fileURLWithPath: "/dev/null"))
        await assertError(.invalidConfiguration) { _ = try await inline.list() }
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.source.path))
    }

    private func assertError(_ expected: StorageBackendError, file: StaticString = #filePath, line: UInt = #line,
                             operation: () async throws -> Void) async {
        do {
            try await operation()
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? StorageBackendError, expected, file: file, line: line)
        }
    }

    private func shellQuoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func waitForExit(_ ready: () -> Bool) async throws {
        for _ in 0..<150 {
            if ready() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(ready(), "Condition did not become true")
    }

    private final class Fixture {
        let directory: URL
        let remote: URL
        let source: URL
        let download: URL
        let backend: RcloneStorageBackend
        let config: URL
        let commandLog: URL
        let object = StorageObject(key: StorageObjectKey("title/artifact with spaces.aar"), size: 4,
                                   hashes: ["sha256": "edeaaff3f1774ad2888673770c6d64097e391bc362d7d6fb34982ddf0efd18cb"])

        init(recordCommands: Bool = false, failDaemon: Bool = false, daemonStartDelay: Double? = nil) throws {
            guard let binary = RcloneStorageBackend.findExecutable() else {
                throw XCTSkip("rclone absent from /opt/homebrew/bin and PATH; local integration test skipped")
            }
            let fm = FileManager.default
            directory = fm.temporaryDirectory.appendingPathComponent("rclone-\(UUID().uuidString.prefix(8))", isDirectory: true)
            remote = directory.appendingPathComponent("remote root", isDirectory: true)
            source = directory.appendingPathComponent("fixture file")
            download = directory.appendingPathComponent("download file")
            config = directory.appendingPathComponent("rclone.conf")
            commandLog = directory.appendingPathComponent("commands")
            try fm.createDirectory(at: remote, withIntermediateDirectories: true)
            try Data().write(to: config)
            try Data("abc\n".utf8).write(to: source)
            let executable: URL
            if recordCommands {
                let quote = { (path: String) in "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
                executable = directory.appendingPathComponent("rclone-shim")
                let script = """
                    #!/bin/sh
                    printf '%s\\n' "$1" >> \(quote(commandLog.path))
                    \(failDaemon ? "if [ \"$1\" = rcd ]; then exit 1; fi" : "")
                    \(daemonStartDelay.map { "if [ \"$1\" = rcd ]; then /bin/sleep \($0); fi" } ?? "")
                    exec \(quote(binary.path)) "$@"
                    """
                try Data(script.utf8).write(to: executable)
                try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            } else { executable = binary }
            backend = RcloneStorageBackend(remote: ":local:", root: remote.path, executable: executable, config: config)
        }

        deinit { try? FileManager.default.removeItem(at: directory) }

        func commands() throws -> [String] {
            try String(contentsOf: commandLog, encoding: .utf8).split(separator: "\n").map(String.init)
        }

        func assertStagingEmpty() throws {
            let staging = remote.appendingPathComponent(".arcane-upload", isDirectory: true)
            let fm = FileManager.default
            if fm.fileExists(atPath: staging.path) {
                XCTAssertEqual(try fm.contentsOfDirectory(atPath: staging.path), [])
            }
        }
    }
}
final class FollowedDriveMutationTests: XCTestCase {
    func testPersonalMutationCannotTargetTheFollowedFolderID() async throws {
        let backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
            switch args[0] {
            case "about":
                return .init(status: 0, stdout: "{}",
                             stderr: #"{"msg":"'root_folder_id = AccountID' - save this in the config to speed up startup"}"#)
            case "lsjson":
                return .init(status: 0, stdout: #"[{"Name":"Games","IsDir":true,"ID":"FollowedID"}]"#, stderr: "")
            case "deletefile":
                XCTFail("A mutation reached the followed ID: \(args[1]); pinned = \(args.contains("--drive-root-folder-id=FollowedID"))")
                return .init(status: 0, stdout: "", stderr: "")
            default:
                throw StorageBackendError.invalidConfiguration
            }
        }
        let scope = try await backend.resolveScope(reference: "FollowedID")
        do {
            try await backend.scoped(scope).delete(.init("fixture-only.txt"))
            XCTFail("A write-capable backend accepted the followed folder")
        } catch {
            XCTAssertNotNil(error)
        }
    }

    func testPersonalMutationCannotOverlapReferenceInEitherDirection() async throws {
        for (children, expectedAllowed) in [
            (["PersonalID": "ReferenceID"], false),
            (["ReferenceID": "PersonalID"], false),
            (["PersonalID": "UnrelatedChild"], true),
        ] {
            let backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, args, _ in
                switch args[0] {
                case "about":
                    return .init(status: 0, stdout: "{}",
                                 stderr: "'root_folder_id = AccountID' - save this in the config to speed up startup")
                case "lsjson" where args.contains("--recursive"):
                    let id = args.first { $0.hasPrefix("--drive-root-folder-id=") }?.split(separator: "=").last.map(String.init)
                    let child = id.flatMap { children[$0] }
                    return .init(status: 0, stdout: child.map { #"[{"Name":"child","IsDir":true,"ID":"\#($0)"}]"# } ?? "[]", stderr: "")
                case "lsjson":
                    return .init(status: 0, stdout: #"[{"Name":"Games","IsDir":true,"ID":"PersonalID"}]"#, stderr: "")
                case "deletefile":
                    XCTAssertTrue(expectedAllowed, "A mutation crossed the reference boundary")
                    return .init(status: 0, stdout: "", stderr: "")
                default:
                    throw StorageBackendError.invalidConfiguration
                }
            }
            let scope = try await backend.resolveScope(reference: "ReferenceID")
            do {
                try await backend.scoped(scope).delete(.init("fixture-only.txt"))
                XCTAssertTrue(expectedAllowed)
            } catch {
                XCTAssertFalse(expectedAllowed, "\(error)")
            }
        }
    }
}
