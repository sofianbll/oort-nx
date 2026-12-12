import AppKit
import ApplicationServices

// Runner-only driver. Never asks for permissions or drives system consent prompts.
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

func installedApp() -> NSRunningApplication? {
    let path = "/Applications/Oort NX.app"
    return NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.sofianbll.oortnx").first {
        !$0.isTerminated && $0.bundleURL?.path == path
            && $0.executableURL?.path == "\(path)/Contents/MacOS/Oort NX"
    }
}

func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
    return result
}

func names(_ element: AXUIElement) -> [String] {
    [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap { value(element, $0) as? String }
}

func nodes(_ roots: [AXUIElement]) -> [AXUIElement] {
    var elements = roots
    var index = 0
    while index < elements.count && index < 600 {
        elements.append(contentsOf: value(elements[index], kAXChildrenAttribute) as? [AXUIElement] ?? [])
        index += 1
    }
    return Array(elements.prefix(index))
}

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { fail("Missing UI probe command.") }
if command == "pid" {
    guard let running = installedApp() else { exit(1) }
    print(running.processIdentifier)
    exit(0)
}

let trusted = AXIsProcessTrusted()
if command == "preflight" {
    print("AXIsProcessTrusted=\(trusted)")
    print("CGPreflightScreenCaptureAccess=\(CGPreflightScreenCaptureAccess())")
}
guard trusted else { fail("macOS did not authorize Accessibility for the runner driver; no UI actions attempted.") }
if command == "preflight" { exit(0) }
guard let running = installedApp() else { fail("No running Oort NX at the installed path.") }
let app = AXUIElementCreateApplication(running.processIdentifier)
AXUIElementSetMessagingTimeout(app, 1)

func windows() -> [AXUIElement] {
    value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
}

func printSnapshot(_ snapshot: [AXUIElement]) {
    for node in snapshot {
        let role = value(node, kAXRoleAttribute) as? String ?? "?"
        let labels = names(node)
        if !labels.isEmpty { print("AX \(role): \(labels)") }
    }
}

if command == "snapshot" {
    printSnapshot(nodes(windows()))
    exit(0)
}

if command == "ready" {
    let current = windows()
    let visible = current.filter { (value($0, kAXMinimizedAttribute) as? Bool) != true }
    let overlays = nodes(visible).contains { node in
        let role = value(node, kAXRoleAttribute) as? String
        let subrole = value(node, kAXSubroleAttribute) as? String
        return role == "AXSheet" || subrole == "AXDialog" || subrole == "AXSystemDialog"
            || names(node).contains { ["Update unavailable", "Installing update", "Skip setup", "Unsaved settings"].contains($0) }
    }
    guard running.isActive, visible.count == 1, !overlays else {
        fail("The reopened app is not frontmost with one non-modal window (visible: \(visible.count), dialog: \(overlays)).")
    }
    print("Reopened app is frontmost with one non-modal window.")
    exit(0)
}

guard args.count >= 3, ["has", "wait", "press"].contains(command), ["menu", "window"].contains(args[1]) else {
    fail("Expected has|wait|press, menu|window, and an exact label.")
}
let labels = Array(args.dropFirst(2))
let menu = args[1] == "menu"
let deadline = Date().addingTimeInterval(command == "has" ? 0 : 25)
var snapshot: [AXUIElement] = []
repeat {
    let roots = menu ? (value(app, kAXMenuBarAttribute).map { [$0 as! AXUIElement] } ?? []) : windows()
    snapshot = nodes(roots)
    for element in snapshot where names(element).contains(where: labels.contains) {
        if command == "press" {
            if (value(element, kAXEnabledAttribute) as? Bool) == false { continue }
            var actions: CFArray?
            AXUIElementCopyActionNames(element, &actions)
            guard (actions as? [String])?.contains(kAXPressAction) == true else { continue }
            let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
            guard result == .success else { fail("AXPress \(labels) returned \(result.rawValue).") }
            print("Pressed \(labels) in Oort NX \(args[1]).")
        }
        exit(0)
    }
    if command != "has" { Thread.sleep(forTimeInterval: 0.5) }
} while Date() < deadline
if command == "has" { exit(1) }
printSnapshot(snapshot)
fail("Could not \(command) \(labels) in Oort NX \(args[1]).")
