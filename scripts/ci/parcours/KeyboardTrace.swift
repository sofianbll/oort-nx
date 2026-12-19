#if DEBUG
import AppKit

extension ParcoursFixture {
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
