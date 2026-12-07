// Launch a copied Release bundle on a disposable GitHub-hosted Mac; no game or UI input.
import AppKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(EXIT_FAILURE)
}

let env = ProcessInfo.processInfo.environment
guard env["GITHUB_ACTIONS"] == "true", env["RUNNER_ENVIRONMENT"] == "github-hosted",
      let temp = env["RUNNER_TEMP"], CommandLine.arguments.count == 2 else {
    fail("usage on a GitHub-hosted Mac: swift scripts/check_mac_installed.swift /runner/temp/Oort NX.app")
}
let target = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let runnerTemp = URL(fileURLWithPath: temp).resolvingSymlinksInPath()
guard target.path.hasPrefix(runnerTemp.path + "/"), let bundle = Bundle(url: target),
      let identifier = bundle.bundleIdentifier else {
    fail("the installed app must be a bundle copied to runner temporary storage")
}
// AppDataProfile.releaseIdentifiers: this script runs without the app's modules.
guard ["io.github.sofianbll.oortnx", "app.oortnx.mac"].contains(identifier) else {
    fail("not a release identifier: \(identifier)")
}
let home = runnerTemp.appendingPathComponent("oort-launch-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)

@MainActor func smokeLaunch() async {
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    config.createsNewApplicationInstance = true
    config.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path]
    do {
        let app = try await NSWorkspace.shared.openApplication(at: target, configuration: config)
        guard app.bundleURL?.resolvingSymlinksInPath().path == target.path else {
            fail("Launch Services returned a different app bundle")
        }
        defer { if !app.terminate() { _ = app.forceTerminate() } }
        let deadline = Date().addingTimeInterval(30)
        while !app.isFinishedLaunching && !app.isTerminated && Date() < deadline {
            try await Task.sleep(for: .milliseconds(200))
        }
        guard app.isFinishedLaunching, !app.isTerminated else { fail("the installed app did not finish launching") }
        try await Task.sleep(for: .seconds(3))
        guard !app.isTerminated else { fail("the installed app quit during startup") }
        print("Installed app finished launching: \(identifier) (PID \(app.processIdentifier))")
    } catch {
        fail("installed app could not launch: \(error)")
    }
}

await smokeLaunch()
