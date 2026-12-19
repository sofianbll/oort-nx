import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Vision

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
if args == ["frontmost"] {
    print(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
    exit(0)
}
if args.count == 2, args[0] == "ocr" {
    let url = URL(fileURLWithPath: args[1]).resolvingSymlinksInPath()
    guard let output = env["RUNNER_TEMP"],
          url.path.hasPrefix(URL(fileURLWithPath: output).resolvingSymlinksInPath().path + "/oort-parcours-proof/"),
          url.pathExtension == "png" else {
        fail("OCR only reads the runner's Parcours captures.")
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    do {
        let pixels = try Data(contentsOf: url)
        guard let image = NSBitmapImageRep(data: pixels)?.cgImage else { fail("Parcours capture is not an image.") }
        try VNImageRequestHandler(cgImage: image).perform([request])
    }
    catch { fail("OCR failed: \(error)") }
    print((request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"))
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
guard ax, capture, keys, args.count >= 2, let pid = Int32(args[1]), pid > 1,
      let binary = env["OORT_PARCOURS_BINARY"] else {
    fail("Driver target is not the isolated Parcours app.")
}
let title = "Oort NX · Séance Parcours"
func hasForegroundWindow() -> Bool {
    guard let running = NSWorkspace.shared.frontmostApplication, running.isActive,
          running.bundleIdentifier == "org.example.oort.parcours-fixture",
          running.executableURL?.path == binary,
          running.processIdentifier == pid || running.processIdentifier == -1 else { return false }
    // macOS may lose the LaunchServices PID after exec; WindowServer still reports its owner.
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [NSDictionary] ?? []
    return windows.contains {
        ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid
            && ($0[kCGWindowName as String] as? String) == title
    }
}
guard hasForegroundWindow() else { fail("Parcours does not own the foreground window.") }
if args[0] == "foreground" { exit(0) }
let app = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(app, 0.6)
var rawWindows: CFTypeRef?
let status = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &rawWindows)
let windows = (rawWindows as? [AXUIElement] ?? []).filter { (value($0, kAXTitleAttribute) as? String) == title }
guard !windows.isEmpty else { fail("Parcours window is foreground but AXWindows returned \(status.rawValue).") }

switch args[0] {
case "ready": break
case "tree":
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try encoder.encode(tree(windows)), as: UTF8.self))
case "key":
    let keyCodes: [String: Int] = [
        "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
        "confirm": kVK_Return, "cancel": kVK_Escape, "secondary": kVK_Delete, "save": kVK_ANSI_Y,
        "find": kVK_ANSI_F, "a": kVK_ANSI_A, "z": kVK_ANSI_Z,
    ]
    for key in args.dropFirst(2) {
        guard hasForegroundWindow() else {
            fail("Parcours lost the foreground before the next key.")
        }
        guard let code = keyCodes[key],
              let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: false) else {
            fail("Unknown or unavailable key: \(key)")
        }
        if key == "find" {
            down.flags = .maskCommand
            up.flags = .maskCommand
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.09)
    }
default: fail("Unknown Parcours driver command.")
}
