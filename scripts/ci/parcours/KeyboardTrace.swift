#if DEBUG
import AppKit

extension ParcoursFixture {
    private static let axMode = ProcessInfo.processInfo.environment["OORT_AX_DIAGNOSTIC"]
    static var tracesAX: Bool { axMode == "keyboard-reference" || axMode == "no-search-modal" }
    private static var axLines = 0
    private(set) static var axClosures = 0

    static func traceAX(_ event: @autoclosure () -> String) {
        guard tracesAX, axLines < 24 else { return }
        axLines += 1
        trace(event())
    }

    static func axClosed(_ event: @autoclosure () -> String) {
        guard tracesAX else { return }
        axClosures += 1
        traceAX(event())
    }

    nonisolated static func trace(_ event: String) {
        let timestamp = ProcessInfo.processInfo.systemUptime
        FileHandle.standardOutput.write(Data("[keyboard \(timestamp)] \(event)\n".utf8))
    }

    static func traceInput() {
        let names = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification]
        for name in names {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    let window = (note.object as? NSWindow)?.windowNumber ?? 0
                    Self.trace("activation \(name.rawValue) window=\(window)")
                }
            }
        }
    }
}
#endif
