import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

/// The Metal card's install, with a Mac whose Xcode answers as the test says. Nothing is downloaded.
final class MetalInstallTests: XCTestCase {
    private let tested = "32023.922"
    private let newer = "32023.928"
    private let pinned = ["-downloadComponent", "MetalToolchain", "-buildVersion", "27B47"]
    private let any = ["-downloadComponent", "MetalToolchain"]

    /// `installs`: which compiler answers after each request; a request it does not name changes nothing.
    private final class FakeXcode {
        var metal: String?
        var installs: [[String]: String] = [:]
        var status: Int32 = 0
        var output = ""
        private(set) var requests: [[String]] = []

        func download(_ arguments: [String]) -> CommandResult {
            requests.append(arguments)
            if let version = installs[arguments] { metal = version }
            return CommandResult(status: status, stdout: output, stderr: "")
        }

        func compiler() -> CommandResult {
            guard let metal else {
                return CommandResult(status: 1, stdout: "", stderr: "error: cannot execute tool 'metal' due to missing Metal Toolchain")
            }
            return CommandResult(status: 0, stdout: "Apple metal version \(metal) (metalfe-\(metal).4)\n", stderr: "")
        }
    }

    private func install(_ xcode: FakeXcode, allowUntested: Bool = false) -> MetalInstall.Outcome {
        MetalInstall.run(certified: tested, requirements: .current, allowUntested: allowUntested,
                         download: xcode.download, compiler: xcode.compiler)
    }

    /// The Metal card as the player sees it after `outcome`.
    private func shown(_ xcode: FakeXcode, _ outcome: MetalInstall.Outcome) -> SetupItem {
        let facts = SetupFacts(xcodeStatus: 0, metalVersion: xcode.metal, certifiedMetal: tested, allowUntested: false,
                               engine: .missing, engineFolder: URL(fileURLWithPath: "/x"), pinnedCommit: "af616f5",
                               runtimeProblem: nil, keys: .required, keysError: nil, libraryReadable: true)
        let overrides = outcome.failure.map { [SetupItemID.metal: $0] } ?? [:]
        return SetupCheck.applying(overrides, to: SetupCheck.items(from: facts)).first { $0.id == .metal }!
    }

    /// Xcode 27.3 with the 27.2 asset already on the Mac: xcodebuild says 0 at once and installs nothing.
    func testAZeroStatusWithoutMetalAsksForThisXcodesOwnThenShowsTheFailure() {
        let xcode = FakeXcode()
        xcode.output = "Downloaded asset to: /x"
        let outcome = install(xcode)
        XCTAssertEqual(xcode.requests, [pinned, any])
        XCTAssertNotEqual(outcome.result.status, 0)
        XCTAssertTrue(outcome.result.stdout.contains("Downloaded asset"), "the log keeps what xcodebuild said")
        XCTAssertTrue(outcome.result.stderr.contains("missing Metal Toolchain"), "the log keeps what the compiler said")
        let card = shown(xcode, outcome)
        XCTAssertEqual(card.state, .failed)
        XCTAssertEqual(card.detail, "Xcode reported no error, but Metal is still missing. In Xcode, open Settings → Components and get Metal Toolchain.")
    }

    func testThisXcodesOwnMetalIsASuccessWhenItIsTheTestedOne() {
        let xcode = FakeXcode()
        xcode.installs = [any: tested]
        let outcome = install(xcode)
        XCTAssertEqual(xcode.requests, [pinned, any])
        XCTAssertEqual(outcome.result.status, 0)
        XCTAssertNil(outcome.failure)
        XCTAssertEqual(shown(xcode, outcome).state, .ready)
    }

    func testThisXcodesOwnMetalSaysItIsNotTheTestedOneWhenItIsAnother() {
        let xcode = FakeXcode()
        xcode.installs = [any: newer]
        let outcome = install(xcode)
        XCTAssertEqual(xcode.requests, [pinned, any])
        XCTAssertNotEqual(outcome.result.status, 0)
        XCTAssertEqual(outcome.metalVersion, newer)
        let card = shown(xcode, outcome)
        XCTAssertEqual(card.state, .failed)
        XCTAssertEqual(card.detail, "This Xcode installed Metal 32023.928, not the tested 32023.922. Allow untested builds to build with it.")
        XCTAssertEqual(card.action, .main, "the untested override is never what the card does by itself")
    }

    func testAnotherMetalThatStaysNeedsNoSecondRequest() {
        let xcode = FakeXcode()
        xcode.metal = newer
        XCTAssertEqual(shown(xcode, install(xcode)).state, .failed)
        XCTAssertEqual(xcode.requests, [pinned], "a compiler answers: nothing else to ask for")
    }

    func testTheTestedMetalNeedsOneRequest() {
        let xcode = FakeXcode()
        xcode.installs = [pinned: tested]
        let outcome = install(xcode)
        XCTAssertEqual(xcode.requests, [pinned])
        XCTAssertEqual(outcome.result.status, 0)
        XCTAssertNil(outcome.failure)
    }

    func testAnotherMetalIsASuccessOnceUntestedBuildsAreAllowed() {
        let xcode = FakeXcode()
        xcode.installs = [any: newer]
        let outcome = install(xcode, allowUntested: true)
        XCTAssertEqual(outcome.result.status, 0)
        XCTAssertNil(outcome.failure)
    }

    /// xcodebuild said why: the card's sentence comes from its output.
    func testAFailedDownloadKeepsItsOwnCause() {
        let xcode = FakeXcode()
        xcode.status = 70
        xcode.output = "Error: The request timed out."
        let outcome = install(xcode)
        XCTAssertEqual(xcode.requests, [pinned, any])
        XCTAssertEqual(outcome.result.status, 70)
        XCTAssertNil(outcome.failure)
        XCTAssertEqual(SetupCheck.installFailure(.metal, output: outcome.result.stdout, folder: URL(fileURLWithPath: "/x")),
                       "Oort NX could not reach Apple. Check your internet connection, then try again.")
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
