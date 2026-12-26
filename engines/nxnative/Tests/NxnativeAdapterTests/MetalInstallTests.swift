import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

/// The Metal card's install, on a Mac that answers as the test says. Nothing is downloaded.
final class MetalInstallTests: XCTestCase {
    private let tested = FakeMetalMac.tested
    private let newer = FakeMetalMac.newer
    private let pinned = ["-downloadComponent", "MetalToolchain", "-buildVersion", "27B47"]
    private let any = ["-downloadComponent", "MetalToolchain"]

    private var mac: FakeMetalMac!
    private var requests: [[String]] = []

    override func setUp() { mac = FakeMetalMac(); requests = [] }
    override func tearDown() { try? FileManager.default.removeItem(at: mac.root) } // ignored: a test may write nothing

    /// `delivers`: what each request brings; one it does not name brings nothing. The card has looked first, as in the app.
    private func install(certified: String? = nil, allowUntested: Bool = false, status: Int32 = 0, output: String = "",
                         delivers: [[String]: (FakeMetalMac) throws -> Void] = [:]) -> MetalInstall.Outcome {
        let certified = certified ?? tested
        let metal = mac.metal()
        let xcrun = URL(fileURLWithPath: "/usr/bin/xcrun")
        _ = metal.prepare(certified: certified, developerDir: nil, opening: .unlessFailed)
        return MetalInstall.run(
            certified: certified, requirements: .current, allowUntested: allowUntested,
            download: { request in
                self.requests.append(request)
                do { try delivers[request]?(self.mac) } catch { XCTFail("\(error)") }
                return CommandResult(status: status, stdout: output, stderr: "")
            },
            prepare: { metal.prepare(certified: certified, developerDir: nil, opening: .always) },
            xcodeCompiler: {
                (try? self.mac.run(xcrun, TestedMetal.freshQuestion, environment: nil, currentDirectory: nil)) // ignored: a fake never throws here
                    ?? CommandResult(status: -1, stdout: "", stderr: "")
            })
    }

    /// The Metal card the player reads after the install, as `SetupCheckModel` builds it.
    private func card(after outcome: MetalInstall.Outcome, certified: String? = nil, allowUntested: Bool = false) -> SetupItem {
        var facts = SetupFacts(xcodeStatus: 0, metalVersion: outcome.metalVersion, certifiedMetal: certified ?? tested,
                               allowUntested: allowUntested, engine: .missing, engineFolder: mac.root, pinnedCommit: "af616f5",
                               runtimeProblem: nil, keys: .required, keysError: nil, libraryReadable: nil)
        facts.metal = outcome.state
        let base = SetupCheck.items(from: facts)
        let output = [outcome.result.stdout, outcome.result.stderr].joined(separator: "\n")
        let failed: [SetupItemID: SetupOverride] = outcome.result.status == 0 ? [:]
            : [.metal: .failed(outcome.failure ?? SetupCheck.installFailure(.metal, output: output, folder: mac.root))]
        return SetupCheck.applying(SetupCheck.remaining(failed, base: base), to: base).first { $0.id == .metal }!
    }

    private func bringsTested(_ mac: FakeMetalMac) throws { try mac.deliver("27B47", holding: tested) }

    /// Xcode 27.3: `xcrun` goes on refusing the tested compiler after the download. It is the card's loop of 0.6.3.
    func testTheMissingCompilerIsAskedForOnceThenOpened() {
        for xcode in [nil, newer] {
            mac.xcodeMetal = xcode
            requests = []
            let outcome = install(output: "Done downloading", delivers: [pinned: bringsTested])
            XCTAssertEqual(requests, [pinned])
            XCTAssertEqual(outcome.result, CommandResult(status: 0, stdout: "Done downloading", stderr: ""))
            XCTAssertEqual(outcome.metalVersion, tested)
            XCTAssertNil(outcome.failure)
            XCTAssertEqual(card(after: outcome).state, .ready)
            try? FileManager.default.removeItem(at: mac.root) // ignored: what stays fails the next turn
        }
    }

    func testACompilerAlreadyOnThisMacIsNotDownloaded() throws {
        try mac.deliver("27B47", holding: tested)
        XCTAssertEqual(install().result.status, 0)
        XCTAssertEqual(requests, [])
    }

    func testARefusedOpeningIsAFailureWithItsReasonAndNoDownload() throws {
        mac.xcodeMetal = newer
        mac.opens = false
        try mac.deliver("27B47", holding: tested)
        let outcome = install()
        XCTAssertEqual(requests, [])
        XCTAssertEqual(outcome.result.status, 1)
        XCTAssertTrue(outcome.result.stderr.contains("no mountable file systems"), "the log keeps what macOS said")
        let card = card(after: outcome)
        XCTAssertEqual(card.state, .failed)
        XCTAssertEqual(card.chip, "Couldn't open")
        XCTAssertEqual(card.detail, "macOS refused this compiler. Restart your Mac, then try again.")
        XCTAssertEqual(card.actionTitle, "Try again")
        XCTAssertEqual(card.action, .openMetal, "it is on this Mac: nothing to download, nothing to ask")
    }

    /// Every way an install can end badly leaves a card that says why and what to press: never "Install" again in silence.
    func testNoFailureGoesBackToInstall() throws {
        mac.xcodeMetal = newer
        let endings: [(MetalInstall.Outcome, String)] = [
            (install(), "Apple did not deliver the tested version. Try again later, or look for an Oort NX update."),
            // Offline, a silent server and a version Apple withdrew may read the same: the sentence accuses nobody.
            (install(status: 70, output: "Failed fetching catalog for assetType (com.apple.MobileAsset.MetalToolchain)"),
             "The compiler did not arrive. Check your internet connection and try again. If it still fails, look for an Oort NX update."),
            (install(status: 70, output: "The Internet connection appears to be offline."),
             "Oort NX could not reach Apple. Check your internet connection, then try again."),
            (install(status: 70, output: "No space left on device"), "This Mac is out of free space. Free some space, then try again."),
            (install(status: 70), "The cause is unknown. Try again; the details are in the log."),
        ]
        for (outcome, sentence) in endings {
            let card = card(after: outcome)
            XCTAssertEqual(card.state, .failed)
            XCTAssertEqual(card.chip, "Couldn't install")
            XCTAssertEqual(card.detail, sentence)
            XCTAssertEqual(card.actionTitle, "Try again")
            XCTAssertEqual(card.action, .main)
        }
    }

    /// The card's word between the press and the first command.
    func testOnlyAMissingCompilerIsSaidToDownload() {
        func step(_ state: TestedMetal.State?) -> SetupItem {
            let facts = SetupFacts(xcodeStatus: 0, metalVersion: nil, certifiedMetal: tested, allowUntested: false, engine: .missing,
                                   engineFolder: mac.root, pinnedCommit: "af616f5", runtimeProblem: nil, keys: .required, keysError: nil,
                                   libraryReadable: nil)
            return SetupCheck.applying([.metal: MetalInstall.firstStep(state, certified: tested)], to: SetupCheck.items(from: facts))
                .first { $0.id == .metal }!
        }
        XCTAssertEqual(step(.absent).chip, "Downloading…")
        XCTAssertEqual(step(.absent).detail, "Asking Apple for Metal \(tested)…")
        for state: TestedMetal.State? in [nil, .closed(version: tested), .unavailable(.late), .unavailable(.xcode(""))] {
            XCTAssertEqual(step(state).chip, "Opening…", "\(String(describing: state))")
        }
    }

    /// xcodebuild can fail after the compiler arrived: the compiler that opens is the judge.
    func testAFailedDownloadThatBroughtTheCompilerIsASuccess() {
        let outcome = install(status: 70, delivers: [pinned: bringsTested])
        XCTAssertEqual(outcome.result.status, 0)
        XCTAssertEqual(card(after: outcome).state, .ready)
    }

    /// xcodebuild says 0 and brings nothing: never this Xcode's own Metal instead.
    func testAZeroStatusThatBringsNothingIsAFailure() {
        let outcome = install(output: "Downloaded asset to: /x")
        XCTAssertEqual(requests, [pinned])
        XCTAssertNotEqual(outcome.result.status, 0)
        XCTAssertTrue(outcome.result.stdout.contains("Downloaded asset"), "the log keeps what xcodebuild said")
        XCTAssertEqual(outcome.failure, TestedMetal.Problem.notDelivered.sentence)
    }

    /// xcodebuild said why: the card's sentence comes from its output.
    func testAFailedDownloadKeepsItsOwnCause() {
        let outcome = install(status: 70, output: "Error: The request timed out.")
        XCTAssertEqual(requests, [pinned])
        XCTAssertEqual(outcome.result.status, 70)
        XCTAssertNil(outcome.failure)
        XCTAssertEqual(SetupCheck.installFailure(.metal, output: outcome.result.stdout, folder: URL(fileURLWithPath: "/x")),
                       "Oort NX could not reach Apple. Check your internet connection, then try again.")
    }

    // MARK: - Untested builds allowed

    /// Metal arrives while `xcrun` remembers that it is missing: the answer must be a fresh one.
    func testThisXcodesOwnMetalIsAskedForOnlyWhenUntestedBuildsAreAllowed() {
        let bringsNewer: (FakeMetalMac) throws -> Void = { $0.xcodeMetal = self.newer }
        let outcome = install(allowUntested: true, delivers: [any: bringsNewer])
        XCTAssertEqual(requests, [pinned, any])
        XCTAssertEqual(outcome.result.status, 0)
        XCTAssertEqual(outcome.metalVersion, newer)
    }

    func testTheTestedCompilerStillComesFirstWhenUntestedBuildsAreAllowed() throws {
        mac.xcodeMetal = newer
        try mac.deliver("27B47", holding: tested)
        XCTAssertEqual(install(allowUntested: true).metalVersion, tested)
        XCTAssertEqual(requests, [])
    }

    func testACompilerOortDoesNotKnowIsNotAskedFor() {
        let outcome = install(certified: "40000.1")
        XCTAssertEqual(requests, [])
        let card = card(after: outcome, certified: "40000.1")
        XCTAssertEqual(card.chip, "Not installed")
        XCTAssertEqual(card.detail, "This engine needs Metal 40000.1, which this version of Oort NX does not know. Look for an Oort NX update.")
        XCTAssertEqual(card.actionTitle, "Try again")
    }

    /// A failure stays until the card is ready: the tested compiler answers, or the player allows untested builds in the
    /// settings. Another Metal that arrives changes nothing.
    func testAFailureEndsOnlyWhenTheCardIsReady() {
        let failed: [SetupItemID: SetupOverride] = [.metal: .failed("no network"), .engine: .failed("no network")]
        func remaining(_ version: String?, allowUntested: Bool = false, _ overrides: [SetupItemID: SetupOverride]) -> [SetupItemID: SetupOverride] {
            let facts = SetupFacts(xcodeStatus: 0, metalVersion: version, certifiedMetal: tested, allowUntested: allowUntested,
                                   engine: .missing, engineFolder: mac.root, pinnedCommit: "af616f5", runtimeProblem: nil,
                                   keys: .required, keysError: nil, libraryReadable: nil)
            return SetupCheck.remaining(overrides, base: SetupCheck.items(from: facts))
        }
        XCTAssertEqual(remaining(nil, failed), failed)
        XCTAssertEqual(remaining(newer, failed), failed)
        XCTAssertEqual(remaining(tested, failed), [.engine: .failed("no network")])
        XCTAssertEqual(remaining(newer, allowUntested: true, failed), [.engine: .failed("no network")])
        let working: [SetupItemID: SetupOverride] = [.metal: .working("DOWNLOADING…")]
        XCTAssertEqual(remaining(tested, working), working)
    }
}
