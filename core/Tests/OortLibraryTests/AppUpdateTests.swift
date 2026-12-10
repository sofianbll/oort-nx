import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OortLibrary

final class AppUpdateTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("AppUpdate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        try? FileManager.default.removeItem(at: dir)
    }

    func testDevelopmentCopySaysSo() {
        let en = AppLocale(language: .english, region: "US")
        let fr = AppLocale(language: .french, region: "FR")
        let version = ["CFBundleShortVersionString": "0.1.3"]
        XCTAssertEqual(AppUpdate.versionLabel(version, context: en), "0.1.3 (development build)")
        XCTAssertEqual(AppUpdate.versionLabel(version, context: fr), "0.1.3 (version de développement)")
        XCTAssertEqual(AppUpdate.versionLabel(["CFBundleShortVersionString": "0.1.3", "NXLibraryDevelopmentProfile": true], context: fr), "0.1.3 (Dev · Launcher)")
        XCTAssertEqual(AppUpdate.versionLabel(["CFBundleShortVersionString": "0.1.3", "NXLibraryRelease": true], context: fr), "0.1.3")
    }

    /// The development version is the one in progress, and a release never ships under another number.
    func testVersionFileIsTheVersionInProgress() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let version = try String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertNotNil(version.range(of: #"^(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*)){2}(-(alpha|beta|rc)\.[1-9][0-9]*)?$"#, options: .regularExpression))
    }

    func testVersionCompareIsNumeric() {
        XCTAssertTrue(AppUpdate.isNewer("0.10.0", than: "0.9.3"))
        XCTAssertFalse(AppUpdate.isNewer("0.2", than: "0.2.0"))
        XCTAssertFalse(AppUpdate.isNewer("0.1.9", than: "0.2.0"))
        XCTAssertFalse(AppUpdate.isNewer("dev", than: "0.2.0"))
        XCTAssertEqual(AppUpdate.version(fromTag: "v1.0.0"), "1.0.0")
        XCTAssertEqual(AppUpdate.version(fromTag: "1.2"), "1.2")
        XCTAssertNil(AppUpdate.version(fromTag: "v1.0-beta"))
        XCTAssertEqual(AppUpdate.version(fromTag: "v0.5.0-beta.1"), "0.5.0-beta.1")
        for tag in ["v0.5.0-beta", "v0.5.0-beta.0", "v0.5.0-beta.01", "v0.5.0-nightly.1", "v0.5-beta.1", "v0.5.0-beta.1.2", "v0.5.0-", "v0.5.0-beta.x"] {
            XCTAssertNil(AppUpdate.version(fromTag: tag), tag)
        }
    }

    func testPreReleasesComeBeforeTheirRelease() {
        let order = ["0.3.0", "0.4.9", "0.5.0-alpha.2", "0.5.0-alpha.10", "0.5.0-beta.1", "0.5.0-beta.2", "0.5.0-beta.10", "0.5.0-rc.1", "0.5.0", "0.5.1-alpha.1", "0.5.1"]
        for (i, older) in order.enumerated() {
            for (j, newer) in order.enumerated() {
                XCTAssertEqual(AppUpdate.isNewer(newer, than: older), j > i, "\(older) → \(newer)")
            }
        }
        XCTAssertFalse(AppUpdate.isNewer("0.5.0-nightly.1", than: "0.3.0"))
    }

    func testABetaReadsTheListAndAReleaseOnlyTheLatest() throws {
        let repo = try XCTUnwrap(AppUpdate.defaultRepository)
        XCTAssertEqual(AppUpdate.releasesURL(repository: repo, runningVersion: "0.5.0")?.path, "/repos/\(repo)/releases/latest")
        XCTAssertEqual(AppUpdate.releasesURL(repository: repo, runningVersion: "0.5.0-beta.1")?.path, "/repos/\(repo)/releases")
        func entry(_ version: String, draft: Bool = false) throws -> Any {
            let text = releaseJSON.replacingOccurrences(of: "0.3.0", with: version).replacingOccurrences(of: "Bium23/NxLibrary", with: repo)
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            object["draft"] = draft
            return object
        }
        func newest(_ entries: [Any]) throws -> String? {
            AppUpdate.parseReleases(try JSONSerialization.data(withJSONObject: entries), repository: repo)?.version
        }
        XCTAssertEqual(try newest([entry("0.5.0-beta.2"), entry("0.5.0-beta.10"), entry("0.5.0-beta.1")]), "0.5.0-beta.10")
        XCTAssertEqual(try newest([entry("0.5.0-beta.2"), entry("0.5.0"), entry("0.6.0", draft: true), ["tag_name": "v9.9.9"]]), "0.5.0")
        let others = try (1...12).map { number in
            let system = ["windows", "android", "ios"][number % 3]
            var release = try XCTUnwrap(entry("9.0.\(number)") as? [String: Any])
            release["tag_name"] = "\(system)-v9.0.\(number)"
            return release
        }
        let url = try XCTUnwrap(AppUpdate.releasesURL(repository: repo, runningVersion: "0.5.0-beta.1"))
        let pageSize = try XCTUnwrap(url.query()?.split(separator: "&").first { $0.hasPrefix("per_page=") }
            .flatMap { Int($0.dropFirst("per_page=".count)) })
        let page = Array((others.map { $0 as Any } + [try entry("0.5.0-beta.2")]).prefix(pageSize))
        XCTAssertEqual(try newest(page), "0.5.0-beta.2")
        XCTAssertNil(try newest([]))
        XCTAssertEqual(AppUpdate.parseReleases(try JSONSerialization.data(withJSONObject: entry("0.5.0")), repository: repo)?.version, "0.5.0")
    }

    func testABetaIsFoundUnderItsOwnArchiveName() throws {
        let repo = try XCTUnwrap(AppUpdate.defaultRepository)
        let json = releaseJSON.replacingOccurrences(of: "0.3.0", with: "0.5.0-beta.2").replacingOccurrences(of: "Bium23/NxLibrary", with: repo)
        let release = try XCTUnwrap(AppUpdate.parseRelease(Data(json.utf8), repository: repo))
        XCTAssertEqual(release.zipURL.lastPathComponent, "Oort-NX-0.5.0-beta.2.zip")
        XCTAssertTrue(AppUpdate.mayInstall(release, runningVersion: "0.5.0-beta.1", installation: .ok))
        XCTAssertFalse(AppUpdate.mayInstall(release, runningVersion: "0.5.0", installation: .ok))
    }

    private let releaseJSON = """
    {"tag_name": "v0.3.0", "body": "Fixes.", "assets": [
      {"name": "notes.txt", "browser_download_url": "https://example.com/notes.txt", "digest": null},
      {"name": "Oort-NX-0.3.0.zip", "browser_download_url": "https://github.com/Bium23/NxLibrary/releases/download/v0.3.0/Oort-NX-0.3.0.zip", "size": 1024,
       "digest": "sha256:\(String(repeating: "a", count: 64))"}
    ]}
    """

    func testParseReleasePicksNamedAsset() throws {
        let release = try XCTUnwrap(AppUpdate.parseRelease(Data(releaseJSON.utf8)))
        XCTAssertEqual(release.tag, "v0.3.0")
        XCTAssertEqual(release.version, "0.3.0")
        XCTAssertEqual(release.notes, "Fixes.")
        XCTAssertEqual(release.zipURL.lastPathComponent, "Oort-NX-0.3.0.zip")
        XCTAssertEqual(release.digest, "sha256:" + String(repeating: "a", count: 64))
    }

    func testPersonalReleaseUsesNumericDateAsFourthComponent() throws {
        let repo = try XCTUnwrap(AppUpdate.defaultRepository)
        let json = releaseJSON.replacingOccurrences(of: "0.3.0", with: "0.2.1.20261121")
            .replacingOccurrences(of: "Bium23/NxLibrary", with: repo)
        let release = try XCTUnwrap(AppUpdate.parseRelease(Data(json.utf8), repository: repo))
        XCTAssertEqual(release.tag, "v0.2.1.20261121")
        XCTAssertTrue(AppUpdate.isNewer(release.version, than: "0.2.1"))
        XCTAssertTrue(AppUpdate.isNewer(release.version, than: "0.2.1.2"))
        XCTAssertTrue(AppUpdate.isNewer("0.2.1.20261122", than: release.version))
        XCTAssertTrue(AppUpdate.isNewer("0.2.2", than: release.version))
    }

    func testForkSemverFollowsDatedRelease() throws {
        let repo = try XCTUnwrap(AppUpdate.defaultRepository)
        let json = releaseJSON.replacingOccurrences(of: "Bium23/NxLibrary", with: repo)
        let release = try XCTUnwrap(AppUpdate.parseRelease(Data(json.utf8), repository: repo))
        XCTAssertEqual(release.zipURL.lastPathComponent, "Oort-NX-0.3.0.zip")
        XCTAssertTrue(AppUpdate.mayInstall(release, runningVersion: "0.2.1.20261129", installation: .ok))
        XCTAssertFalse(AppUpdate.isNewer("0.2.1.20261129", than: release.version))
        XCTAssertEqual(AppUpdate.versionLabel(["CFBundleShortVersionString": release.version, AppUpdate.releaseMarker: true]), "0.3.0")
    }

    private func changingAsset(_ change: (inout [String: Any]) -> Void) throws -> Data {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(releaseJSON.utf8)) as? [String: Any])
        var assets = try XCTUnwrap(object["assets"] as? [[String: Any]])
        change(&assets[1])
        object["assets"] = assets
        return try JSONSerialization.data(withJSONObject: object)
    }

    func testDownloadSourceIsPublicProjectRepository() {
        XCTAssertEqual(AppUpdate.defaultRepository, "sofianbll/oort-nx")
    }

    func testRejectsReleaseWithoutDigest() throws {
        XCTAssertNil(AppUpdate.parseRelease(try changingAsset { $0.removeValue(forKey: "digest") }))
    }

    func testRejectsReleaseWithoutDownloadSize() throws {
        XCTAssertNil(AppUpdate.parseRelease(try changingAsset { $0.removeValue(forKey: "size") }))
    }

    func testRejectsOversizedOrEmptyDownload() throws {
        for size: Int64 in [0, -1, 536_870_913] {
            XCTAssertNil(AppUpdate.parseRelease(try changingAsset { $0["size"] = size }))
        }
    }

    func testRejectsDownloadFromAnotherRepositoryOrHost() throws {
        for url in [
            "http://github.com/Bium23/NxLibrary/releases/download/v0.3.0/Oort-NX-0.3.0.zip",
            "https://github.com/other/project/releases/download/v0.3.0/Oort-NX-0.3.0.zip",
            "https://github.com.evil.example/Bium23/NxLibrary/releases/download/v0.3.0/Oort-NX-0.3.0.zip",
            "https://user:password@github.com/Bium23/NxLibrary/releases/download/v0.3.0/Oort-NX-0.3.0.zip",
            "https://github.com/Bium23/NxLibrary/releases/download/v0.2.0/Oort-NX-0.3.0.zip"
        ] {
            XCTAssertNil(AppUpdate.parseRelease(try changingAsset { $0["browser_download_url"] = url }), url)
        }
    }

    private let successorURL = "https://github.com/Bium23/Arcane/releases/download/v0.3.0/Oort-NX-0.3.0.zip"

    func testSuccessorRepositoryAssetIsAccepted() throws {
        let json = try changingAsset { $0["browser_download_url"] = successorURL }
        let release = try XCTUnwrap(AppUpdate.parseRelease(json, successor: "Bium23/Arcane"))
        XCTAssertEqual(release.zipURL.absoluteString, successorURL)
        XCTAssertNotNil(AppUpdate.parseRelease(Data(releaseJSON.utf8), successor: "Bium23/Arcane"))
    }

    func testWithoutSuccessorOnlyTheConfiguredPathIsAccepted() throws {
        let json = try changingAsset { $0["browser_download_url"] = successorURL }
        XCTAssertNil(AppUpdate.parseRelease(json, successor: nil))
    }

    func testForkDoesNotAcceptUpstreamReleaseAssets() throws {
        let fork = try XCTUnwrap(AppUpdate.defaultRepository)
        let renamed = try changingAsset { $0["browser_download_url"] = successorURL }
        XCTAssertNil(AppUpdate.parseRelease(renamed, repository: fork))
        XCTAssertNil(AppUpdate.parseRelease(Data(releaseJSON.utf8), repository: fork))
        let wrongCase = try changingAsset {
            $0["browser_download_url"] = "https://github.com/Bium23/arcane/releases/download/v0.3.0/Oort-NX-0.3.0.zip"
        }
        XCTAssertNil(AppUpdate.parseRelease(wrongCase, successor: "Bium23/Arcane"),
                     "the path must match GitHub's spelling exactly")
    }

    func testForkReleaseAcceptsOnlyItsExactRepository() throws {
        let fork = try XCTUnwrap(AppUpdate.defaultRepository)
        XCTAssertEqual(AppUpdate.successorRepository, "oortnx/oortnx-app")
        for (assetRepository, accepted) in [(fork, true), ("oortnx/oortnx-app", true), ("sofianbll/NxLibrary", false),
                                            ("Oortnx/oortnx-app", false), ("oortnx/Oortnx-app", false),
                                            ("oortnx/oortnx-site", false), ("oortnx/oortnx-app-alpha", false),
                                            ("oortnx/oort-nx", false), ("sofianbll/oortnx-app", false),
                                            ("SomeoneElse/oort-nx", false), ("sofianbll/Oort-NX", false),
                                            ("Sofianbll/oort-nx", false), ("sofianbll/nxlibrary", false)] {
            let data = try changingAsset {
                $0["browser_download_url"] = "https://github.com/\(assetRepository)/releases/download/v0.3.0/Oort-NX-0.3.0.zip"
            }
            XCTAssertEqual(AppUpdate.parseRelease(data, repository: fork) != nil, accepted, assetRepository)
            XCTAssertEqual(AppUpdate.parseReleases(data, repository: fork) != nil, accepted, assetRepository)
        }
    }

    func testArcaneNamedArchiveIsNotOurs() throws {
        let data = try changingAsset {
            $0["name"] = "NXLibrary-0.3.0.zip"
            $0["browser_download_url"] = "https://github.com/Bium23/NxLibrary/releases/download/v0.3.0/NXLibrary-0.3.0.zip"
        }
        XCTAssertNil(AppUpdate.parseRelease(data))
    }

    func testDownloadBudgetAndGitHubRedirectBoundary() {
        XCTAssertTrue(AppUpdate.downloadWithinLimit(received: 1024, expected: 1024))
        XCTAssertFalse(AppUpdate.downloadWithinLimit(received: 1025, expected: 1024))
        XCTAssertFalse(AppUpdate.downloadWithinLimit(received: 1, expected: 536_870_913))
        XCTAssertFalse(AppUpdate.downloadWithinLimit(received: 0, expected: 0))
        XCTAssertTrue(AppUpdate.trustedDownloadURL(URL(string: "https://release-assets.githubusercontent.com/example?signature=test")!))
        XCTAssertFalse(AppUpdate.trustedDownloadURL(URL(string: "https://release-assets.githubusercontent.com.evil.example/example")!))
        XCTAssertFalse(AppUpdate.trustedDownloadURL(URL(string: "https://github.com:444/example")!))
    }

    // An update could send the player's download to an unrelated host.
    func testDownloadDelegateRefusesUntrustedRedirects() throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let source = try XCTUnwrap(URL(string: "https://github.com/download"))
        let trusted = try XCTUnwrap(URL(string: "https://release-assets.githubusercontent.com/update.zip"))
        let other = try XCTUnwrap(URL(string: "https://example.invalid/update.zip"))
        let response = try XCTUnwrap(HTTPURLResponse(url: source, statusCode: 302, httpVersion: nil, headerFields: nil))
        let task = session.downloadTask(with: source)
        let delegate = AppUpdateDownload(expectedBytes: 4, progress: { _ in }, complete: { _, _, _ in })
        for (destination, allowed) in [(trusted, true), (other, false)] {
            let decided = expectation(description: "Redirect decision for \(destination)")
            delegate.urlSession(session, task: task, willPerformHTTPRedirection: response,
                                newRequest: URLRequest(url: destination)) {
                XCTAssertEqual($0?.url, allowed ? destination : nil)
                decided.fulfill()
            }
            wait(for: [decided], timeout: 1)
        }
    }

    #if os(macOS)
    // A transfer with the wrong declared length, or too many received bytes, could keep running.
    func testDownloadDelegateCancelsInvalidProgress() throws {
        let url = try XCTUnwrap(URL(string: "https://example.invalid/update.zip"))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let cases: [(received: Int64, declared: Int64, allowed: Bool)] =
            [(2, 4, true), (2, -1, true), (2, 5, false), (5, -1, false)]
        for (received, declared, allowed) in cases {
            let observed = XCTestExpectation(description: "Progress or cancellation for \(received)/\(declared)")
            let task = session.downloadTask(with: url) { _, _, error in
                if !allowed {
                    XCTAssertEqual((error as? URLError)?.code, .cancelled)
                    observed.fulfill()
                }
            }
            let delegate = AppUpdateDownload(expectedBytes: 4, progress: { value in
                XCTAssertTrue(allowed)
                XCTAssertEqual(value, 0.5)
                if allowed { observed.fulfill() }
            }, complete: { _, _, _ in XCTFail("No file is delivered by a progress callback") })
            // These suspended tasks are never resumed, so only the delegate can cancel them here.
            delegate.urlSession(session, downloadTask: task, didWriteData: received,
                                totalBytesWritten: received, totalBytesExpectedToWrite: declared)
            XCTAssertEqual(XCTWaiter.wait(for: [observed], timeout: 5), .completed)
            if allowed { XCTAssertEqual(task.state, .suspended) }
        }
    }

    // An incomplete or oversized file could be delivered to the updater as a finished download.
    func testDownloadDelegateRejectsWrongFinalFileLength() throws {
        let url = try XCTUnwrap(URL(string: "https://github.com/update.zip"))
        let files = try [3, 4, 5].map { size in
            let file = dir.appendingPathComponent("payload-\(size)")
            try Data(repeating: 1, count: size).write(to: file)
            return (file, size == 4, expectation(description: "Completion for \(file.lastPathComponent)"))
        }
        let checked = expectation(description: "Final file lengths checked against a trusted response")
        let fixture = UpdateDownloadResponse { session, task in
            XCTAssertEqual(task.response?.url, url)
            for (file, exact, result) in files {
                let delegate = AppUpdateDownload(expectedBytes: 4, progress: { _ in }, complete: { path, response, error in
                    XCTAssertEqual(path, exact ? file : nil)
                    XCTAssertEqual(response?.url, url)
                    if exact { XCTAssertNil(error) }
                    else { XCTAssertEqual((error as? URLError)?.code, .cannotDecodeContentData) }
                    result.fulfill()
                })
                // Feed the completed response directly so no progress callback can reject the wrong length first.
                delegate.urlSession(session, downloadTask: task, didFinishDownloadingTo: file)
                delegate.urlSession(session, task: task, didCompleteWithError: nil)
            }
            checked.fulfill()
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [UpdateDownloadStub.self]
        let session = URLSession(configuration: config, delegate: fixture, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        session.downloadTask(with: url).resume()
        wait(for: files.map { $0.2 } + [checked], timeout: 5)
    }
    #endif

    func testRequirementsAreReadFromTheNotesAndHidden() {
        let notes = "Faster loading.\n\n<!-- nxlibrary-requires xcode=27.2 engine=2716f78f01e90a9f9bbf0d09e7a798903525962f -->\n"
        let (requirements, shown) = AppUpdate.requirements(in: notes)
        XCTAssertEqual(requirements, AppUpdate.Requirements(minimumXcode: "27.2",
                                                            engineCommit: "2716f78f01e90a9f9bbf0d09e7a798903525962f"))
        XCTAssertEqual(shown, "Faster loading.")
        XCTAssertEqual(AppUpdate.requirements(in: "Just notes.").0, AppUpdate.Requirements())
        XCTAssertEqual(AppUpdate.requirements(in: "Just notes.").1, "Just notes.")
    }

    func testRequirementsLineRoundTrips() {
        let line = AppUpdate.requirementsLine(minimumXcode: "27.1", engineCommit: "abc")
        XCTAssertEqual(line, "<!-- nxlibrary-requires xcode=27.1 engine=abc -->")
        XCTAssertEqual(AppUpdate.requirements(in: line).0, AppUpdate.Requirements(minimumXcode: "27.1", engineCommit: "abc"))
    }

    func testRequirementsReadTheMinimumMacOSAndIgnoreWhatIsMalformed() {
        func macOS(_ value: String) -> String? {
            AppUpdate.requirements(in: "<!-- nxlibrary-requires xcode=27.2 engine=abc macos=\(value) -->").0.minimumMacOS
        }
        XCTAssertEqual(macOS("27"), "27")
        XCTAssertEqual(macOS("26.1"), "26.1")
        XCTAssertEqual(macOS("26.0.1"), "26.0.1")
        for bad in ["", "x", "26.", ".26", "-26", "+26", "26.1.2.3", "26..1", "26.1-beta", "٢٦", "99999999999999999999"] {
            XCTAssertNil(macOS(bad), bad)
        }
        let before = AppUpdate.requirements(in: "<!-- nxlibrary-requires xcode=27.2 engine=abc -->").0
        XCTAssertNil(before.minimumMacOS, "a release published before the key reads as before")
        XCTAssertEqual(before, AppUpdate.Requirements(minimumXcode: "27.2", engineCommit: "abc"))
        XCTAssertEqual(AppUpdate.requirements(in: "<!-- nxlibrary-requires macos=27 -->").0,
                       AppUpdate.Requirements(minimumMacOS: "27"))
    }

    func testRequirementsLineWritesTheMinimumMacOSWhenGiven() {
        let line = AppUpdate.requirementsLine(minimumXcode: "27.1", engineCommit: "abc", minimumMacOS: "26.0")
        XCTAssertEqual(line, "<!-- nxlibrary-requires xcode=27.1 engine=abc macos=26.0 -->")
        XCTAssertEqual(AppUpdate.requirements(in: line).0,
                       AppUpdate.Requirements(minimumXcode: "27.1", engineCommit: "abc", minimumMacOS: "26.0"))
    }

    func testNeededMacOSComparesWithTheRunningSystem() {
        func needed(_ minimum: String?, _ major: Int, _ minor: Int = 0, _ patch: Int = 0) -> String? {
            AppUpdate.neededMacOS(AppUpdate.Requirements(minimumMacOS: minimum),
                                  running: OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch))
        }
        XCTAssertEqual(needed("27", 26, 6, 1), "27", "older")
        XCTAssertEqual(needed("26.1", 26, 0, 9), "26.1")
        XCTAssertEqual(needed("26.1.2", 26, 1, 1), "26.1.2")
        XCTAssertNil(needed("27", 27), "equal, one number")
        XCTAssertNil(needed("26.1", 26, 1), "equal, two numbers")
        XCTAssertNil(needed("26.1.2", 26, 1, 2), "equal, three numbers")
        XCTAssertNil(needed("26", 27, 2), "newer")
        XCTAssertNil(needed("26.1", 27, 0))
        XCTAssertNil(needed("26.1.2", 26, 2))
        XCTAssertNil(needed(nil, 10), "no key: as before")
    }

    func testMacOSVersionLabelDropsAZeroPatchOnly() {
        func label(_ major: Int, _ minor: Int, _ patch: Int) -> String {
            AppUpdate.label(OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch))
        }
        XCTAssertEqual(label(26, 1, 0), "26.1")
        XCTAssertEqual(label(26, 1, 2), "26.1.2")
        XCTAssertEqual(label(27, 0, 0), "27.0")
    }

    func testParseReleaseSplitsRequirementsFromNotes() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(releaseJSON.utf8)) as? [String: Any])
        object["body"] = "Notes.\n<!-- nxlibrary-requires xcode=27.2 engine=abc -->"
        let release = try XCTUnwrap(AppUpdate.parseRelease(JSONSerialization.data(withJSONObject: object)))
        XCTAssertEqual(release.notes, "Notes.")
        XCTAssertEqual(release.requirements.minimumXcode, "27.2")
    }

    func testRequirementNotes() {
        let r = AppUpdate.Requirements(minimumXcode: "27.2", engineCommit: "2716f78f01e90a9f9bbf0d09e7a798903525962f")
        XCTAssertEqual(AppUpdate.requirementNotes(r, installedXcode: "27.1", currentEngine: "ee369f09984f"), [
            "New portings need Xcode 27.2; this Mac has 27.1. Update Xcode from the App Store first. Your games keep playing.",
            "It comes with nxnative 2716f78: after the restart, Setup downloads it in one step.",
        ])
        XCTAssertEqual(AppUpdate.requirementNotes(r, installedXcode: "27.2", currentEngine: "2716f78f01e90a9f9bbf0d09e7a798903525962f"), [])
        XCTAssertEqual(AppUpdate.requirementNotes(AppUpdate.Requirements(), installedXcode: nil, currentEngine: "x"), [])
        XCTAssertEqual(AppUpdate.requirementNotes(r, installedXcode: nil, currentEngine: "2716f78f01e90a9f9bbf0d09e7a798903525962f"), [],
                       "no Xcode at all is the Setup check's job")
        XCTAssertEqual(AppUpdate.neededXcode(r, installedXcode: "27.1"), "27.2")
        XCTAssertNil(AppUpdate.neededXcode(r, installedXcode: "27.2.1"))
    }

    /// The app reads the installed Xcode as `xcodebuild -version`'s first line, "Xcode 27.2": the word before
    /// the number must not make a current Xcode look older (0.1.4 asked to update Xcode 27.2 to 27.2).
    func testRequirementNotesReadXcodebuildsOwnLine() {
        let r = AppUpdate.Requirements(minimumXcode: "27.2", engineCommit: nil)
        XCTAssertNil(AppUpdate.neededXcode(r, installedXcode: "Xcode 27.2"))
        XCTAssertNil(AppUpdate.neededXcode(r, installedXcode: "Xcode 27.3"))
        XCTAssertEqual(AppUpdate.neededXcode(r, installedXcode: "Xcode 27.1"), "27.2")
        XCTAssertEqual(AppUpdate.requirementNotes(r, installedXcode: "Xcode 27.2", currentEngine: "x"), [])
    }

    /// The release metadata reader reads these two values from the sources.
    func testReleaseScriptCanReadTheRequirements() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let requirements = try String(contentsOf: root.appendingPathComponent("engines/nxnative/NxnativeAdapter/Setup/ToolchainRequirements.swift"), encoding: .utf8)
        XCTAssertNotNil(requirements.range(of: #"minimumXcode: "[0-9.]+""#, options: .regularExpression))
        let viewModel = try String(contentsOf: root.appendingPathComponent("apps/mac/OortMac/ViewModels/AppViewModel.swift"), encoding: .utf8)
        XCTAssertNotNil(viewModel.range(of: #"let defaultPinnedEngineCommit = "[0-9a-f]{40}""#, options: .regularExpression))
        let script = try String(contentsOf: root.appendingPathComponent("scripts/release_metadata.py"), encoding: .utf8)
        XCTAssertTrue(script.contains("nxlibrary-requires"))
    }

    func testParseReleaseWithoutAssetIsNil() {
        let json = #"{"tag_name": "v0.3.0", "body": "", "assets": [{"name": "Other.zip", "browser_download_url": "https://e.com/o.zip"}]}"#
        XCTAssertNil(AppUpdate.parseRelease(Data(json.utf8)))
        XCTAssertNil(AppUpdate.parseRelease(Data("not json".utf8)))
    }

    func testDigestMatchMismatchMissing() throws {
        let file = dir.appendingPathComponent("a.zip")
        try Data("hello".utf8).write(to: file)
        let sha = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
        XCTAssertEqual(AppUpdate.checkDigest(file, expected: "sha256:" + sha), .match)
        XCTAssertEqual(AppUpdate.checkDigest(file, expected: "sha256:" + String(repeating: "0", count: 64)), .mismatch)
        XCTAssertEqual(AppUpdate.checkDigest(file, expected: nil), .missing)
        XCTAssertEqual(AppUpdate.checkDigest(file, expected: "md5:abc"), .missing)
    }

    func testLaterIsPerVersion() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let hourAgo = now.addingTimeInterval(-3600)
        XCTAssertFalse(AppUpdate.shouldOffer("0.2.0", laterVersion: "0.2.0", laterAt: hourAgo, now: now))
        XCTAssertTrue(AppUpdate.shouldOffer("0.2.1", laterVersion: "0.2.0", laterAt: hourAgo, now: now))
        XCTAssertTrue(AppUpdate.shouldOffer("0.2.0", laterVersion: "0.2.0", laterAt: now.addingTimeInterval(-25 * 3600), now: now))
        XCTAssertTrue(AppUpdate.shouldOffer("0.2.0", laterVersion: nil, laterAt: nil, now: now))
    }

    func testCheckEvery24Hours() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(AppUpdate.shouldCheck(lastCheck: nil, now: now))
        XCTAssertFalse(AppUpdate.shouldCheck(lastCheck: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(AppUpdate.shouldCheck(lastCheck: now.addingTimeInterval(-25 * 3600), now: now))
    }

    func testRepositoryOverride() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: dir.appendingPathComponent("test-preferences").path))
        XCTAssertEqual(AppUpdate.repository(defaults: defaults), AppUpdate.defaultRepository)
        defaults.set("someone/NXLibrary", forKey: AppUpdate.repositoryOverrideKey)
        XCTAssertEqual(AppUpdate.repository(defaults: defaults), "someone/NXLibrary")
        defaults.set("not a repo", forKey: AppUpdate.repositoryOverrideKey)
        XCTAssertEqual(AppUpdate.repository(defaults: defaults), AppUpdate.defaultRepository)
    }
}

#if os(macOS)
private final class UpdateDownloadStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Length": "4"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(repeating: 1, count: 4))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class UpdateDownloadResponse: NSObject, URLSessionDownloadDelegate {
    private let received: @Sendable (URLSession, URLSessionDownloadTask) -> Void

    init(received: @escaping @Sendable (URLSession, URLSessionDownloadTask) -> Void) {
        self.received = received
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        received(session, downloadTask)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { XCTFail("Could not obtain a synthetic download response: \(error)") }
    }
}
#endif
