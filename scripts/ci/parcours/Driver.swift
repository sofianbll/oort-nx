import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Vision

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

func value(_ element: AXUIElement, _ attribute: String, trace: AXTrace? = nil) -> CFTypeRef? {
    var result: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &result)
    trace?.record(attribute, status, hasValue: result != nil)
    guard status == .success else { return nil }
    return result
}

final class AXTrace: Encodable {
    var reads: [String: Int] = [:]
    var childrenGaps: [String] = []
    var capped = false
    var alternate: [AXNode] = []
    fileprivate var related: [AXUIElement] = []
    fileprivate var sampled = 0
    fileprivate var lastOutcome = ""

    private enum CodingKeys: String, CodingKey { case reads, childrenGaps, capped, alternate, sampled }

    func record(_ attribute: String, _ status: AXError, hasValue: Bool) {
        let outcome = status == .success ? (hasValue ? "0" : "nil") : String(status.rawValue)
        lastOutcome = outcome
        reads["\(attribute):\(outcome)", default: 0] += 1
    }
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

func tree(_ roots: [AXUIElement], trace: AXTrace? = nil, limit: Int = 600) -> [AXNode] {
    var nodes: [AXNode] = []
    func visit(_ element: AXUIElement, depth: Int) {
        guard nodes.count < limit, depth < 30 else { trace?.capped = true; return }
        func read(_ attribute: String) -> CFTypeRef? { value(element, attribute, trace: trace) }
        var actions: CFArray?
        let status = AXUIElementCopyActionNames(element, &actions)
        trace?.record("actions", status, hasValue: actions != nil)
        let text = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute]
            .compactMap { read($0) as? String }.filter { !$0.isEmpty }
        let role = read(kAXRoleAttribute) as? String ?? "?"
        nodes.append(.init(depth: depth, role: role,
                           text: text, actions: actions as? [String] ?? [],
                           enabled: read(kAXEnabledAttribute) as? Bool,
                           focused: read(kAXFocusedAttribute) as? Bool,
                           selected: read(kAXSelectedAttribute) as? Bool))
        let rawChildren = read(kAXChildrenAttribute)
        let children = rawChildren as? [AXUIElement]
        if let trace, depth <= 3 {
            if (children?.isEmpty ?? true), trace.childrenGaps.count < 20 {
                let result = children == nil ? (rawChildren == nil ? "no value" : "unexpected type") : "empty"
                trace.childrenGaps.append("\(nodes.count - 1) \(role) depth=\(depth) \(result), AXChildren=\(trace.lastOutcome)")
            }
            if trace.sampled < 12, role != "AXButton", role != "AXStaticText" {
                trace.sampled += 1
                for attribute in ["AXVisibleChildren", "AXContents"] {
                    for child in read(attribute) as? [AXUIElement] ?? [] {
                        if trace.related.count == 12 { break }
                        if !(children ?? []).contains(child), !trace.related.contains(child) { trace.related.append(child) }
                    }
                }
            }
        }
        for child in children ?? [] {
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
if args == ["ocr-witnesses"] {
    guard let output = env["RUNNER_TEMP"] else { fail("Parcours OCR witness root missing") }
    let root = URL(fileURLWithPath: output).resolvingSymlinksInPath()
    let folder = root.appendingPathComponent("oort-parcours-proof/diagnostic-ax/ocr")
    guard folder.resolvingSymlinksInPath().path == folder.path else { fail("Parcours OCR witness path redirected") }
    for (name, word) in [("positif", "AZERTY"), ("negatif", "QWERTY")] {
        let url = folder.appendingPathComponent("\(name).png")
        guard url.resolvingSymlinksInPath().path == url.path, !FileManager.default.fileExists(atPath: url.path) else {
            fail("Parcours OCR witness destination already used or redirected")
        }
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1100, pixelsHigh: 732,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fail("OCR witness bitmap unavailable") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let frame = CGRect(x: 0, y: 0, width: 1100, height: 732)
        context.cgContext.clear(frame)
        NSColor.white.setFill()
        NSBezierPath(rect: frame.insetBy(dx: 1, dy: 1)).fill()
        NSAttributedString(string: word, attributes: [.font: NSFont.systemFont(ofSize: 64), .foregroundColor: NSColor.black])
            .draw(at: CGPoint(x: 405, y: 327))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { fail("OCR witness PNG unavailable") }
        do {
            try png.write(to: url)
        } catch { fail("OCR witness write failed: \(error)") }
    }
    exit(0)
}
if args.count == 2, args[0] == "ocr" {
    let url = URL(fileURLWithPath: args[1]).resolvingSymlinksInPath()
    guard let output = env["RUNNER_TEMP"],
          url.path.hasPrefix(URL(fileURLWithPath: output).resolvingSymlinksInPath().path + "/oort-parcours-proof/"),
          url.pathExtension == "png" else {
        fail("OCR only reads the runner's Parcours captures.")
    }
    let pixels: Data
    do {
        pixels = try Data(contentsOf: url)
    } catch {
        let error = error as NSError
        fail("OCR read failed: \(error.domain) (\(error.code))")
    }
    let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
    guard pixels.starts(with: signature), let bitmap = NSBitmapImageRep(data: pixels) else {
        fail("OCR PNG decode failed (\(pixels.count) bytes)")
    }
    guard let image = bitmap.cgImage else { fail("OCR decoded PNG has no CGImage") }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    do {
        try VNImageRequestHandler(cgImage: image).perform([request])
    } catch {
        let error = error as NSError
        fail("OCR Vision failed on \(image.width)x\(image.height): \(error.domain) (\(error.code))")
    }
    guard let results = request.results else { fail("OCR Vision returned no results object") }
    print(results.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"))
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
case "tree-diagnostic":
    struct Report: Encodable { let windowStatus: Int32; let primary: [AXNode]; let trace: AXTrace }
    let trace = AXTrace()
    let primary = tree(windows, trace: trace)
    trace.alternate = tree(trace.related, limit: 120)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let report = Report(windowStatus: status.rawValue, primary: primary, trace: trace)
    print(String(decoding: try encoder.encode(report), as: UTF8.self))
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
