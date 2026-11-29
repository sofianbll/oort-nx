import SwiftUI
import OortLibrary
import NxnativeAdapter

struct NextendoClientDialog: View {
    @ObservedObject var settings: SettingsEditor
    let onClose: () -> Void
    @State private var draft = ""
    @State private var focus: SeleneConfirmButton = .confirm
    @FocusState private var fieldFocused: Bool
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization

    private var valid: Bool { draft.isEmpty || NextendoAuthorization.validClientID(draft) }

    var body: some View {
        ZStack {
            SeleneTheme.scrim45.ignoresSafeArea().contentShape(Rectangle()).onTapGesture(perform: onClose)
            SeleneConfirmDialog(title: L10n.text("Nextendo client ID", context: localization),
                                message: L10n.text("Public OAuth client ID for sign-in and online play. Clear the field to use the build default.", context: localization),
                                 confirmTitle: "Done", confirmEnabled: valid, focus: $focus,
                                onCancel: onClose, onConfirm: save) {
                field
                    .seleneFont(.text)
                    .foregroundColor(SeleneTheme.ink)
                    .padding(canvas.u(SeleneTokens.Space.medium))
                    .oortWell(radius: canvas.u(SeleneTokens.Radius.content))
                    .padding(.top, canvas.u(SeleneTokens.Space.large))
                if !valid {
                    Text(NextendoError.clientID.localizedDescription)
                        .foregroundColor(SeleneTheme.danger)
                        .seleneFont(.text)
                }
            }
        }
        .onAppear {
            #if DEBUG
            if oortProbeStill { return }
            #endif
            draft = settings.settings.nextendoClientID ?? NextendoLaunch.buildClientID ?? ""
            fieldFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .nxSettingsGamepadAction)) { note in
            guard let action = note.object as? GamepadAction else { return }
            switch action {
            case .navigateUp: fieldFocused = true
            case .navigateLeft: focus = .left
            case .navigateRight: focus = .right
            case .confirm: focus == .confirm ? save() : onClose()
            case .cancel: onClose()
            default: break
            }
        }
    }

    @ViewBuilder private var field: some View {
        #if DEBUG
        if oortProbeStill {
            Text(draft.isEmpty ? L10n.text("Nextendo client ID", context: localization) : draft)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else { textField }
        #else
        textField
        #endif
    }

    private var textField: some View {
        TextField(L10n.text("Nextendo client ID", context: localization), text: $draft)
            .textFieldStyle(.plain)
            .focused($fieldFocused)
            .onSubmit(save)
            .onExitCommand(perform: onClose)
    }

    #if DEBUG
    private var oortProbeStill = false

    func oortProbeDraft(_ draft: String) -> Self {
        var view = self
        view.oortProbeStill = true
        view._draft = State(initialValue: draft)
        return view
    }

    func oortProbeSave() { save() }
    #endif

    private func save() {
        guard valid else { return }
        settings.settings.nextendoClientID = draft.isEmpty || draft == NextendoLaunch.buildClientID ? nil : draft
        onClose()
    }
}
