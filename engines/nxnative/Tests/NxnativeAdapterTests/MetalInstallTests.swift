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

    private func bringsTested(_ mac: FakeMetalMac) throws { try mac.deliver("27B47", holding: tested) }

    /// Xcode 27.3: `xcrun` goes on refusing the tested compiler after the download. It is the card's loop of 0.6.3.
    func testTheMissingCompilerIsAskedForOnceThenOpened() {
        for xcode in [nil, newer] {
            mac.xcodeMetal = xcode
            requests = []
            let outcome = install(output: "Done downloading", delivers: [pinned: bringsTested])
            XCTAssertEqual(requests, [pinned])
            XCTAssertEqual(outcome, .init(result: CommandResult(status: 0, stdout: "Done downloading", stderr: ""), metalVersion: tested, failure: nil))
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
        XCTAssertEqual(outcome.metalVersion, newer, "the compiler the next probe finds, so the failure stays")
        guard case .failed(let sentence)? = outcome.failure else { return XCTFail("no reason") }
        XCTAssertTrue(sentence.contains("no mountable file systems"), sentence)
        XCTAssertTrue(outcome.result.stderr.contains(sentence), "the log says it too")
    }

    /// xcodebuild says 0 and brings nothing: never this Xcode's own Metal instead.
    func testAZeroStatusThatBringsNothingIsAFailure() {
        let outcome = install(output: "Downloaded asset to: /x")
        XCTAssertEqual(requests, [pinned])
        XCTAssertNotEqual(outcome.result.status, 0)
        XCTAssertTrue(outcome.result.stdout.contains("Downloaded asset"), "the log keeps what xcodebuild said")
        XCTAssertEqual(outcome.failure, .failed(TestedMetal.Problem.notDelivered.message))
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
        XCTAssertEqual(outcome.failure, .failed("Apple offers no Metal 40000.1 for this Xcode. Update Xcode, or allow untested builds."))
    }

    /// The failure sends the player to Xcode: once a compiler answers, the card must stop saying it is missing.
    func testAFailureEndsWhenAnotherCompilerAnswers() {
        let failed: [SetupItemID: SetupOverride] = [.metal: .failed("missing"), .engine: .failed("no network")]
        XCTAssertEqual(SetupCheck.remaining(failed, base: [], metalBefore: nil, metalNow: nil), failed)
        XCTAssertEqual(SetupCheck.remaining(failed, base: [], metalBefore: nil, metalNow: newer), [.engine: .failed("no network")])
        XCTAssertEqual(SetupCheck.remaining(failed, base: [], metalBefore: newer, metalNow: newer), failed,
                       "a failure that names this compiler stays")
        let working: [SetupItemID: SetupOverride] = [.metal: .working("DOWNLOADING…")]
        XCTAssertEqual(SetupCheck.remaining(working, base: [], metalBefore: nil, metalNow: newer), working)
    }
}
