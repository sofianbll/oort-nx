#if DEBUG
import SwiftUI

/// Offscreen probes only (apps/mac/Tests/CatalogAppChecks): what some views draw, as they draw it. Each is nil until a
/// probe sets it, and nothing in the app reads them; Release builds do not contain this type.
@MainActor enum OortProbeObserver {
    /// An action bar key: title, focused, enabled.
    static var actionKey: ((String, Bool, Bool) -> Void)?
    /// A status dot's text.
    static var statusText: ((String) -> Void)?
    /// Screen-space hit targets for the assistant's synthetic pointer.
    static var frame: ((AnyHashable, CGRect) -> Void)?
}

extension View {
    @MainActor @ViewBuilder func oortProbeFrame(_ id: AnyHashable) -> some View {
        if let record = OortProbeObserver.frame {
            onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { record(id, $0) }
        } else {
            self
        }
    }
}
#endif
