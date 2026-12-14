// Observe the exact Release app via LaunchServices. No synthetic input or consent prompts.
import AppKit
import ApplicationServices

struct ProbeError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success ? value : nil
}

func labels(in application: AXUIElement) -> [String] {
    var elements = attribute(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
    var labels: [String] = []
    for index in 0..<600 {
        guard index < elements.count else { break }
        let element = elements[index]
        for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
            if let label = attribute(element, key) as? String { labels.append(label) }
        }
        elements.append(contentsOf: attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [])
    }
    return labels
}

/// The player's own first-launch answer to the library-copy notice; no system consent is touched.
func pressContinue(in application: AXUIElement) -> Bool {
    var elements = attribute(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
    for index in 0..<600 {
        guard index < elements.count else { break }
        let element = elements[index]
        let names = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap { attribute(element, $0) as? String }
        if names.contains("Continue") {
            var actions: CFArray?
            AXUIElementCopyActionNames(element, &actions)
            let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
            print("Continue candidate: role \(attribute(element, kAXRoleAttribute) as? String ?? "?"), actions \(actions as? [String] ?? []), press \(result.rawValue)")
            if result == .success { return true }
        }
        elements.append(contentsOf: attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [])
    }
    return false
}

@MainActor func probe() async throws {
    let environment = ProcessInfo.processInfo.environment
    let args = CommandLine.arguments
    let identifier = "app.oortnx.mac"
    guard environment["GITHUB_ACTIONS"] == "true", environment["RUNNER_ENVIRONMENT"] == "github-hosted",
          let temp = environment["RUNNER_TEMP"], args.count == 6 else { throw ProbeError("Not the CI probe") }
    let root = URL(fileURLWithPath: temp).resolvingSymlinksInPath().path
    let target = URL(fileURLWithPath: args[1]).resolvingSymlinksInPath()
    let output = args[5]
    guard target.path.hasPrefix(root + "/"), output.hasPrefix(root + "/"),
          AXIsProcessTrusted(), CGPreflightScreenCaptureAccess(),
          NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty else {
        throw ProbeError("The runner lacks AX/capture authorization, or the target is not isolated")
    }
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    configuration.createsNewApplicationInstance = true
    configuration.environment = ["OORT_HEADLESS_INPUT": "1"]
    let running = try await NSWorkspace.shared.openApplication(at: target, configuration: configuration)
    defer { if !running.isTerminated { _ = running.forceTerminate() } }
    guard running.bundleURL?.resolvingSymlinksInPath().path == target.path,
          running.bundleIdentifier == identifier,
          running.executableURL?.resolvingSymlinksInPath().path == target.path + "/Contents/MacOS/Oort NX",
          Bundle(url: target)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == args[2] else {
        throw ProbeError("LaunchServices did not open the expected version at the installed path")
    }
    let pid = running.processIdentifier
    let application = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(application, 0.5)
    let deadline = Date().addingTimeInterval(22)
    var observed: [String] = []
    var window: Int?
    var ready = false
    var acknowledgedCopyNotice = false
    repeat {
        if running.isTerminated { break }
        if running.isActive {
            observed = labels(in: application)
            if observed.contains("Before updating your library"), !acknowledgedCopyNotice {
                acknowledgedCopyNotice = pressContinue(in: application)
                if !acknowledgedCopyNotice, CGPreflightPostEventAccess(), running.isActive,
                   let down = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true),
                   let up = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: false) {
                    // Return answers the notice's default button, as its hint says.
                    down.post(tap: .cghidEventTap)
                    up.post(tap: .cghidEventTap)
                    acknowledgedCopyNotice = true
                    print("Continue was not pressable through AX; sent Return")
                } else if acknowledgedCopyNotice { print("Pressed Continue on the library-copy notice") }
                else { print("Library-copy notice: no way to answer it (postEvents=\(CGPreflightPostEventAccess()))") }
                try await Task.sleep(for: .milliseconds(500))
                continue
            }
            let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
            window = windows.first { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid
                && ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0
            }.flatMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue }
            let playtime = observed.joined(separator: "\n")
            ready = window != nil && observed.contains(args[3]) && playtime.localizedCaseInsensitiveContains("playtime")
                && playtime.range(of: "\\b\(args[4])\\s*m\\b", options: .regularExpression) != nil
            if ready { break }
        }
        try await Task.sleep(for: .milliseconds(300))
    } while Date() < deadline
    try observed.joined(separator: "\n").write(toFile: output + ".ax.txt", atomically: true, encoding: .utf8)
    if let window {
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-l", String(window), output + ".png"]
        try capture.run()
        capture.waitUntilExit()
        guard capture.terminationStatus == 0 else { throw ProbeError("Window capture failed") }
    }
    guard ready else { throw ProbeError("No visible library with \(args[3]) and \(args[4]) minutes. See AX evidence.") }
    guard running.terminate() else { throw ProbeError("Oort did not accept Quit") }
    let quitDeadline = Date().addingTimeInterval(12)
    while !running.isTerminated && Date() < quitDeadline { try await Task.sleep(for: .milliseconds(150)) }
    guard running.isTerminated else { throw ProbeError("Oort did not quit before replacement") }
    print("\(args[2]) · PID \(pid) · \(args[3]) · rendered playtime \(args[4])m · quit")
}

do { try await probe() }
catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(EXIT_FAILURE)
}
