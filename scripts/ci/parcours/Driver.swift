import AppKit
import ApplicationServices
import Carbon.HIToolbox

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
    return result
}

struct AXNode: Encodable {
    let depth: Int
    let role: String
    let text: [String]
    let actions: [String]
    let enabled: Bool?
    let focused: Bool?
    let selected: Bool?
}

func tree(_ roots: [AXUIElement]) -> [AXNode] {
    var nodes: [AXNode] = []
    func visit(_ element: AXUIElement, depth: Int) {
        guard nodes.count < 600, depth < 30 else { return }
        var actions: CFArray?
        AXUIElementCopyActionNames(element, &actions)
        let text = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute]
            .compactMap { value(element, $0) as? String }.filter { !$0.isEmpty }
        nodes.append(.init(depth: depth, role: value(element, kAXRoleAttribute) as? String ?? "?",
                           text: text, actions: actions as? [String] ?? [],
                           enabled: value(element, kAXEnabledAttribute) as? Bool,
                           focused: value(element, kAXFocusedAttribute) as? Bool,
                           selected: value(element, kAXSelectedAttribute) as? Bool))
        for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            visit(child, depth: depth + 1)
        }
    }
    for window in roots { visit(window, depth: 0) }
    return nodes
}

let env = ProcessInfo.processInfo.environment
guard env["GITHUB_ACTIONS"] == "true", env["RUNNER_ENVIRONMENT"] == "github-hosted" else {
    fail("The Parcours driver only runs on a disposable GitHub runner.")
}
let args = Array(CommandLine.arguments.dropFirst())
if args == ["temporary-root"] {
    print(FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL.path)
    exit(0)
}
if args == ["diagnostic"], let binary = env["OORT_PARCOURS_BINARY"] {
    let active = NSWorkspace.shared.frontmostApplication
    print("foreground=\(active?.processIdentifier ?? 0) id=\(active?.bundleIdentifier ?? "none")")
    let targets = NSRunningApplication.runningApplications(withBundleIdentifier: "org.example.oort.parcours-fixture")
        .filter { $0.executableURL?.path == binary }
    for target in targets {
        let app = AXUIElementCreateApplication(target.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.6)
        var result: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &result)
        let windows = result as? [AXUIElement] ?? []
        let titles = windows.map { value($0, kAXTitleAttribute) as? String ?? "?" }
        print("target=\(target.processIdentifier) active=\(target.isActive) hidden=\(target.isHidden) policy=\(target.activationPolicy.rawValue) AXWindows=\(status.rawValue) titles=\(titles)")
    }
    print("WindowServer, all owners and layers:")
    let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [NSDictionary] ?? []
    for window in windows { print(window) }
    exit(0)
}
let ax = AXIsProcessTrusted()
let capture = CGPreflightScreenCaptureAccess()
let keys = CGPreflightPostEventAccess()
if args == ["preflight"] {
    print("AX=\(ax) screenCapture=\(capture) postEvents=\(keys)")
    guard ax, capture, keys else { fail("A required macOS authorization is unavailable; no permission requested.") }
    exit(0)
}
guard ax, capture, keys, args.count >= 2, let pid = Int32(args[1]),
      let running = NSRunningApplication(processIdentifier: pid),
      running.bundleIdentifier == "org.example.oort.parcours-fixture",
      running.executableURL?.path == env["OORT_PARCOURS_BINARY"] else {
    fail("Driver target is not the isolated Parcours app.")
}
let app = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(app, 0.6)
let windows = value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
guard running.isActive, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, !windows.isEmpty else {
    fail("Parcours has no foreground window.")
}

switch args[0] {
case "ready":
    guard windows.contains(where: {
        (value($0, kAXTitleAttribute) as? String)?.contains("Séance Parcours") == true
    }) else { fail("The fixture window has not opened.") }
case "tree":
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try encoder.encode(tree(windows)), as: UTF8.self))
case "key":
    let keyCodes: [String: Int] = [
        "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
        "confirm": kVK_Return, "cancel": kVK_Escape, "secondary": kVK_Delete,
    ]
    for key in args.dropFirst(2) {
        guard running.isActive, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            fail("Parcours lost the foreground before the next key.")
        }
        guard let code = keyCodes[key],
              let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: false) else {
            fail("Unknown or unavailable key: \(key)")
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.09)
    }
default: fail("Unknown Parcours driver command.")
}
