import AppKit
import SwiftUI

/// Hooks the Selene screen into its parent's regular input route.
struct PlayersScreenHost: View {
    @StateObject var model: PlayersScreenModel
    @ObservedObject var controller: GameControllerService
    let input: Notification.Name
    let canHandleInput: () -> Bool
    let onClose: () -> Void

    @Environment(\.seleneHintsCovered) private var covered
    @State private var monitor: Any?

    var body: some View {
        let screen = PlayersScreen(model: model, onClose: onClose)
        screen
            // At the start, and when the question that covered it has closed: its answer changed the players.
            .task(id: covered) { if !covered { await model.load() } }
            .onReceive(controller.$connectedControllers) { model.update($0) }
            .onReceive(NotificationCenter.default.publisher(for: input)) { event in
                guard !covered, canHandleInput(), let action = event.object as? GamepadAction else { return }
                screen.handleController(action)
            }
            .onAppear {
                SoundEffectService.shared.openPlace = .players
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard !covered, canHandleInput(), !NativeMenuCommands.shared.isTracking,
                          let window = event.window, window.isKeyWindow, !window.isSheet,
                          window.attachedSheet == nil, NSApp.modalWindow == nil else { return event }
                    return screen.handleKey(event)
                }
            }
            .onDisappear {
                SoundEffectService.shared.openPlace = nil
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
}
