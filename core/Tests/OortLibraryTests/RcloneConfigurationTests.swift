import XCTest

final class CloudLibraryActivationTests: XCTestCase {
    func testSavedActivationCannotChangeAnotherConnection() throws {
        let base = CloudLibraryPreference(storage: "fixture:Games", enabled: false)
        let choice = try XCTUnwrap(CloudLibraryActivation(base, connection: "old", enabled: true))
        XCTAssertTrue(choice.applying(to: base, connection: "old").enabled)
        XCTAssertFalse(choice.applying(to: base, connection: "new").enabled)
        let different = CloudLibraryPreference(storage: "fixture:Other", enabled: false)
        XCTAssertEqual(choice.applying(to: different, connection: "old"), different)
    }
}
@testable import OortLibrary

final class RcloneConfigurationTests: XCTestCase {
    func testOnlyAnAbandonedPrivateConfigurationIsRemoved() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("snapshots-\(UUID())")
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("rclone.conf")
        try Data("[fixture]\n".utf8).write(to: source)
        let snapshot = try await RcloneConfigSnapshot.capture(executable: URL(fileURLWithPath: "/usr/bin/false"), config: source) { _, _, _ in
            throw StorageBackendError.invalidConfiguration
        }
        let living = snapshot.config.deletingLastPathComponent()
        XCTAssertThrowsError(try OortSystem.DirectoryLease(living), "a copy in use keeps its lease") {
            XCTAssertTrue($0 is OortSystem.FileLockBusy)
        }
        let abandoned = root.appendingPathComponent(RcloneConfigSnapshot.prefix + UUID().uuidString)
        try OortSystem.makeCredentialDirectory(abandoned)
        try Data("token".utf8).write(to: abandoned.appendingPathComponent("rclone.conf"))
        let other = root.appendingPathComponent(RcloneConfigSnapshot.prefix + "notes")
        try fm.createDirectory(at: other, withIntermediateDirectories: false)
        RcloneConfigSnapshot.removeAbandoned(in: root)
        XCTAssertTrue(fm.fileExists(atPath: abandoned.path), "a recent one may belong to an older version still running")
        RcloneConfigSnapshot.removeAbandoned(in: root, olderThan: 0)
        XCTAssertFalse(fm.fileExists(atPath: abandoned.path))
        XCTAssertTrue(fm.fileExists(atPath: other.path))
        withExtendedLifetime(snapshot) {}
    }

    // Completing a cloud operation must not leave the player's copied credentials on disk.
    func testSnapshotIsRemovedAfterLastOwnerReleasesIt() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) } // ignored: best-effort fixture cleanup
        let original = root.appendingPathComponent("rclone.conf")
        let contents = Data("[fixture]\ntoken = synthetic\n".utf8)
        try contents.write(to: original)
        let unused = root.appendingPathComponent("rclone")
        var first: RcloneConfigSnapshot? = try await RcloneConfigSnapshot.capture(executable: unused, config: original) { _, _, _ in
            XCTFail("An explicit configuration does not need a command")
            throw StorageBackendError.invalidConfiguration
        }
        var last = first
        let copy = try XCTUnwrap(first).config
        let directory = copy.deletingLastPathComponent()
        defer { try? fm.removeItem(at: directory) } // ignored: remove the synthetic snapshot even if the check fails
        first = nil
        XCTAssertEqual(try Data(contentsOf: copy), contents)
        withExtendedLifetime(last) {}
        last = nil
        // The task that made the copy can let go of it a moment after it answers.
        for _ in 0..<500 where fm.fileExists(atPath: directory.path) { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertFalse(fm.fileExists(atPath: directory.path))
        XCTAssertEqual(try Data(contentsOf: original), contents)
    }

    // Sweeping old configurations must not interrupt a cloud operation still using its copy.
    func testSweepPreservesOldLeasedSnapshot() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) } // ignored: best-effort fixture cleanup
        let living = root.appendingPathComponent(RcloneConfigSnapshot.prefix + UUID().uuidString, isDirectory: true)
        let abandoned = root.appendingPathComponent(RcloneConfigSnapshot.prefix + UUID().uuidString, isDirectory: true)
        let contents = Data("[fixture]\n".utf8)
        for directory in [living, abandoned] {
            try OortSystem.makeCredentialDirectory(directory)
            try contents.write(to: directory.appendingPathComponent("rclone.conf"))
        }
        let lease = try OortSystem.DirectoryLease(living)
        // Make both snapshots eligible regardless of the wall clock.
        RcloneConfigSnapshot.removeAbandoned(in: root, olderThan: -.infinity)
        XCTAssertEqual(try Data(contentsOf: living.appendingPathComponent("rclone.conf")), contents)
        XCTAssertFalse(fm.fileExists(atPath: abandoned.path))
        withExtendedLifetime(lease) {}
    }

    func testApprovedSourceIdentityOutlivesMissingFolderAndRestart() throws {
        let path = "Games/Switch/Jeux"
        let a = CloudDriveScope.Folder(path: path, id: "FolderA")
        let b = CloudDriveScope.Folder(path: path, id: "FolderB")
        let initial = CloudDriveScope(remote: "fixture", account: "account", library: .init(path: "Games", id: "GamesID"), sources: a)
        func next(_ found: CloudDriveScope.Folder?, previous: CloudDriveScope) throws -> CloudDriveScope {
            var scope = CloudDriveScope(remote: initial.remote, account: initial.account, library: initial.library)
            scope.resolveSources(found, at: path, previous: previous)
            return try JSONDecoder().decode(CloudDriveScope.self, from: JSONEncoder().encode(scope))
        }
        let absent = try next(nil, previous: initial)
        XCTAssertEqual(absent.approvedSources, a)
        XCTAssertNil(absent.sources)
        XCTAssertEqual(try next(a, previous: absent).sources, a)
        var replacement = try next(b, previous: absent)
        XCTAssertEqual(replacement.sourcesIdentityChanged, true)
        XCTAssertNil(replacement.sources)
        XCTAssertNil(try next(a, previous: replacement).sources)
        replacement.clearSourcesApproval()
        XCTAssertEqual(try next(b, previous: replacement).sources, b)
    }

    func testPortableConfigBesideExecutableOrLinkCannotReplaceBundledDefault() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: root) }
        let directory = root.appendingPathComponent("portable", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let executable = directory.appendingPathComponent("rclone")
        let link = root.appendingPathComponent("rclone")
        try Data().write(to: executable)
        try files.createSymbolicLink(at: link, withDestinationURL: executable)
        XCTAssertTrue(RcloneConfiguration.sharesDefaultConfiguration(link, environment: [:]))
        let config = directory.appendingPathComponent("rclone.conf")
        try Data().write(to: config)
        XCTAssertFalse(RcloneConfiguration.sharesDefaultConfiguration(executable, environment: [:]))
        XCTAssertFalse(RcloneConfiguration.sharesDefaultConfiguration(link, environment: [:]))
        XCTAssertTrue(RcloneConfiguration.sharesDefaultConfiguration(link,
            environment: ["RCLONE_CONFIG": root.appendingPathComponent("shared.conf").path]))
    }

    func testLegacyPreferenceAndDisabledSelection() {
        XCTAssertFalse(CloudLibraryPreference(storage: nil, enabled: nil).enabled)
        XCTAssertEqual(CloudLibraryPreference(storage: "gdrive", enabled: nil).root, "Games")
        let legacy = CloudLibraryPreference(storage: " gdrive:Library/Arcade ", enabled: nil)
        XCTAssertEqual(legacy.remote, "gdrive")
        XCTAssertEqual(legacy.root, "Library/Arcade")
        XCTAssertTrue(legacy.enabled)
        XCTAssertFalse(CloudLibraryPreference(storage: legacy.storage, enabled: false).enabled)
        XCTAssertNil(CloudLibraryPreference(storage: "bad,remote:Games", enabled: nil).remote)
        XCTAssertNil(CloudLibraryPreference(storage: "gdrive:../Games", enabled: nil).remote)
        let folderFirst = CloudLibraryPreference(storage: ":New Games", enabled: nil)
        XCTAssertNil(folderFirst.remote)
        XCTAssertEqual(folderFirst.storage, ":New Games")
    }

    func testSourcesRootDefaultsToLibraryGameFilesOrUsesAnIndependentPath() {
        XCTAssertEqual(CloudLibraryPreference(storage: nil, enabled: nil).sourcesRoot, "Games/GameFiles")
        XCTAssertEqual(CloudLibraryPreference(storage: "drive:Games/Switch/Arcane-nx/", enabled: true).sourcesRoot,
                       "Games/Switch/Arcane-nx/GameFiles")
        for library in ["Games/Switch/Arcane-nx", "Archive/Arcane"] {
            let preference = CloudLibraryPreference(storage: "drive:\(library)", enabled: true, sourcesRoot: "Games/Switch/Jeux")
            XCTAssertEqual(preference.storage, "drive:\(library)")
            XCTAssertEqual(preference.sourcesRoot, "Games/Switch/Jeux")
            XCTAssertEqual(preference.sourcesStorage, "drive:Games/Switch/Jeux")
        }
        for invalid in ["", " ", "../Jeux", "other:Jeux", "/Games/Jeux"] {
            let preference = CloudLibraryPreference(storage: "drive:Archive", enabled: true, sourcesRoot: invalid)
            XCTAssertNil(preference.sourcesRootOverride)
            XCTAssertEqual(preference.sourcesRoot, "Archive/GameFiles")
        }
    }

    func testListParsesFileRemotesAndReportsConfigurationNotNetworkStatus() throws {
        let remotes = try RcloneConfiguration.parseRemotes(Self.list)
        XCTAssertEqual(remotes.map(\.name), ["gdrive", "other drive"])
        XCTAssertEqual(remotes.map(\.type), ["drive", "sftp"])
        let config = CloudLibraryPreference(storage: "gdrive:Games", enabled: false)
        XCTAssertEqual(config.connection(in: remotes), .connected(remotes[0]))
        XCTAssertEqual(config.connection(in: []), .notConnected)
        XCTAssertEqual(config.connection(in: nil), .unknown)
        XCTAssertEqual(CloudLibraryPreference(storage: nil, enabled: true).connection(in: nil), .notConnected)
        XCTAssertThrowsError(try RcloneConfiguration.parseRemotes("gdrive:"))
    }

    func testConnectEncryptsBeforeBrowserAndVerifiesRemote() async throws {
        let fixture = Fixture([
            .ok(Self.list),
            CommandResult(status: 1, stdout: "", stderr: "Error: config file is NOT encrypted"),
            .ok(), .ok(), .ok(),
            .ok(#"[{"name":"gdrive-2","type":"drive","source":"file"}]"#),
        ])
        let passwordCommand = "/synthetic/read-rclone-password"
        let remote = try await PlatformServices.$scoped.withValue(.init(rclonePasswordCommand: passwordCommand)) {
            try await fixture.client.connect(clientID: "fake-client", secret: "fake-secret")
        }
        XCTAssertEqual(remote.name, "gdrive-2")
        let commands = await fixture.recorder.commands
        let flags = ["--ask-password=false", "--config", fixture.config.path,
                     "--password-command", passwordCommand]
        XCTAssertEqual(commands, [
            ["listremotes", "--json"], ["config", "encryption", "check"],
            ["KEYCHAIN"], ["config", "encryption", "set"], ["config", "encryption", "check"],
            ["AUTHORIZE", "gdrive-2"],
            ["listremotes", "--json"],
        ].map { ["KEYCHAIN", "AUTHORIZE"].contains($0[0]) ? $0 : $0 + flags })
    }

    func testEncryptedConfigIsNotChangedAndFailureDropsProcessOutput() async throws {
        let fixture = Fixture([.ok(Self.list), .ok(), CommandResult(status: 1,
            stdout: "fake-secret", stderr: #"{"access_token":"fake-token"}"#)])
        do {
            _ = try await fixture.client.connect(clientID: "fake-client", secret: "fake-secret")
            XCTFail("OAuth failed")
        } catch {
            XCTAssertEqual(error as? RcloneConfiguration.Failure, .connect)
            XCTAssertFalse(error.localizedDescription.contains("fake-"))
        }
        let commands = await fixture.recorder.commands
        XCTAssertEqual(commands.count, 3)
        XCTAssertFalse(commands.contains(["KEYCHAIN"]))
    }

    func testReadOnlyFolderTestRejectsFilesAndDisconnectDeletesOnlyLocalConfig() async throws {
        let folder = Fixture([.ok(Self.list), .ok(#"{"IsDir":true}"#), .ok("synthetic-file"), .ok()])
        let config = CloudLibraryPreference(storage: "gdrive:Games", enabled: true)
        try await folder.client.test(config)
        try await folder.client.disconnect("gdrive")
        let commands = await folder.recorder.commands.map { Array($0.prefix(3)) }
        XCTAssertEqual(commands, [["listremotes", "--json", "--ask-password=false"],
                                  ["lsjson", "gdrive:Games", "--stat"], ["lsf", "gdrive:Games", "--max-depth"],
                                  ["config", "delete", "gdrive"]])

        let file = Fixture([.ok(Self.list), .ok(#"{"IsDir":false}"#)])
        do {
            try await file.client.test(config)
            XCTFail("A file is not a folder")
        } catch {
            XCTAssertEqual(error as? RcloneConfiguration.Failure, .test)
        }
        let count = await file.recorder.commands.count
        XCTAssertEqual(count, 2)
    }

    func testDisconnectCanKeepTheGoogleClientAndNeverHandlesItsValues() async throws {
        let signedIn = "[gdrive]\ntype = drive\nclient_id = XXX\nclient_secret = XXX\ntoken = XXX\n"
        let fixture = Fixture([.ok(signedIn), .ok()])
        try await fixture.client.disconnect("gdrive", keepingClient: true)
        let commands = await fixture.recorder.commands
        XCTAssertEqual(commands.map { Array($0.prefix { !$0.hasPrefix("--ask") }) }, [
            ["config", "redacted", "gdrive"], ["config", "update", "gdrive", "token=", "--non-interactive", "--no-output"],
        ])

        // A missing or unreadable client never reaches the write.
        for result in [.ok("[gdrive]\ntoken = XXX\n"), CommandResult(status: 1, stdout: "", stderr: "")] {
            let failed = Fixture([result])
            do {
                try await failed.client.disconnect("gdrive", keepingClient: true)
                XCTFail("The client is not available")
            } catch {
                XCTAssertNotNil(error as? RcloneConfiguration.Failure)
            }
            let attempted = await failed.recorder.commands.map { Array($0.prefix(3)) }
            XCTAssertEqual(attempted, [["config", "redacted", "gdrive"]])
        }
        do {
            try await Fixture([]).client.disconnect("gdrive:", keepingClient: true)
            XCTFail("An invalid name reaches no process")
        } catch { XCTAssertEqual(error as? RcloneConfiguration.Failure, .disconnect) }
    }

    func testAnAccountSaysWhatRcloneKeepsWithoutItsValues() async throws {
        func account(_ lines: String) async throws -> RcloneAccount {
            try await Fixture([.ok("[gdrive]\ntype = drive\n" + lines)]).client.account("gdrive")
        }
        let signedIn = try await account("client_id = XXX\nclient_secret = XXX\ntoken = XXX\n")
        XCTAssertEqual(signedIn, RcloneAccount(hasClient: true, isSignedIn: true))
        let shared = try await account("token = XXX\n")
        XCTAssertEqual(shared, RcloneAccount(hasClient: false, isSignedIn: true))
        let half = try await account("client_id = XXX\nclient_secret =\n")
        XCTAssertEqual(half, RcloneAccount(hasClient: false, isSignedIn: false))
        XCTAssertFalse(String(describing: signedIn).contains("XXX"))
        do {
            _ = try await Fixture([.init(status: 1, stdout: "fake-secret", stderr: "fake-secret")]).client.account("gdrive")
            XCTFail("An unreadable configuration is not an answer")
        } catch {
            XCTAssertEqual(error as? RcloneConfiguration.Failure, .configuration)
            XCTAssertFalse(error.localizedDescription.contains("fake-"))
        }
    }

    func testDisconnectRejectsFailedSaveEvenWhenRcloneReturnsZero() async throws {
        let writeFailure = CommandResult(status: 0, stdout: "", stderr: "ERROR : Failed to save config after 10 tries: fixture-credential")
        for keep in [false, true] {
            let replies: [CommandResult] = keep ? [.ok("[gdrive]\nclient_id = XXX\nclient_secret = XXX\n"), writeFailure] : [writeFailure]
            do {
                try await Fixture(replies).client.disconnect("gdrive", keepingClient: keep)
                XCTFail("An unsuccessful write is not disconnection")
            } catch {
                XCTAssertEqual(error as? RcloneConfiguration.Failure, .disconnect)
                XCTAssertFalse(error.localizedDescription.contains("fixture-credential"))
            }
        }
    }

    func testSigningInAgainSendsNoClientWhenRcloneKeptIt() {
        XCTAssertEqual(RcloneConfiguration.signInParameters(client: nil, replacing: true),
                       ["config_is_local": "true", "config_refresh_token": "true"])
        XCTAssertEqual(RcloneConfiguration.signInParameters(client: ("id", "secret"), replacing: false),
                       ["client_id": "id", "client_secret": "secret", "config_is_local": "true", "scope": "drive"])
    }

    func testCloudConnectionFailuresHaveDistinctRecoveryWithoutLeakingOutput() async {
        let samples: [(Int32, String, CloudLibraryFailure, CloudLibraryFailure.Action)] = [
            (1, #"{"msg":"Failed to create file system: lookup www.googleapis.com: no such host"}"#, .offline, .retry),
            (1, #"{"msg":"oauth2: invalid_grant: fake-token"}"#, .authentication, .reconnect),
            (1, "token expired", .authentication, .reconnect),
            (1, "googleapi: Error 401: Unauthorized", .authentication, .reconnect),
            (3, "directory not found", .folderMissing, .chooseFolder),
            (1, "googleapi: Error 403: storageQuotaExceeded", .quotaFull, .manageDriveStorage),
            (1, "googleapi: Error 403: Drive storage quota exceeded", .quotaFull, .manageDriveStorage),
            (1, "googleapi: Error 403: rateLimitExceeded", .rateLimited, .retry),
            (1, "googleapi: Error 403: Forbidden", .unavailable, .retry),
        ]
        for (status, stderr, failure, action) in samples {
            let fixture = Fixture([.ok(Self.list), .init(status: status, stdout: "", stderr: stderr)])
            do {
                try await fixture.client.test(.init(storage: "gdrive:Games", enabled: true))
                XCTFail("A failed command cannot verify a folder")
            } catch {
                let issue = error as? CloudLibraryFailure ?? .unavailable
                XCTAssertEqual(issue, failure)
                XCTAssertEqual(issue.action, action)
                XCTAssertFalse(error.localizedDescription.contains("fake-token"))
            }
        }
    }

    private static let list = """
    [
        {"name":"gdrive","type":"drive","source":"file","description":"do not display"},
        {"name":"other drive","type":"sftp","source":"file"},
        {"name":"external","type":"sftp","source":"environment"},
        {"name":"unexpected,options","type":"drive","source":"file"}
    ]
    """

    private struct Fixture {
        let config = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("rclone.conf")
        let recorder: Recorder
        init(_ replies: [CommandResult]) { recorder = Recorder(replies) }
        var client: RcloneConfiguration {
            let recorder = recorder
            return RcloneConfiguration(executable: URL(fileURLWithPath: "/fake/rclone"), config: config,
                run: { _, args, _ in await recorder.run(args) },
                ensurePassword: { await recorder.recordPassword() },
                authorize: { _, _, _, name, _, replacing in
                    let result = await recorder.run(["AUTHORIZE", name])
                    guard result.status == 0, !replacing else { throw RcloneConfiguration.Failure.connect }
                })
        }
    }

    private actor Recorder {
        var commands: [[String]] = []
        var replies: [CommandResult]
        init(_ replies: [CommandResult]) { self.replies = replies }
        func run(_ args: [String]) -> CommandResult {
            commands.append(args)
            return replies.isEmpty ? CommandResult(status: 1, stdout: "", stderr: "") : replies.removeFirst()
        }
        func recordPassword() { commands.append(["KEYCHAIN"]) }
    }
}

private extension CommandResult {
    static func ok(_ stdout: String = "") -> Self { .init(status: 0, stdout: stdout, stderr: "") }
}
