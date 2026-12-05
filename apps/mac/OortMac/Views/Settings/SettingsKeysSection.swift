import SwiftUI
import OortLibrary
import NxnativeAdapter

/// Porting → Keys: the private copy of prod.keys that new portings need.
struct SettingsKeysSection: View {
    @ObservedObject var viewModel: AppViewModel
    /// The imported keys (`SetupModel`), observed on their own.
    @ObservedObject var setup: SetupModel
    let onActions: ([SettingsRowAction]) -> Void

    @Environment(\.seleneFocusedRowID) private var focusedRowTitle
    @Environment(\.seleneFocusedButton) private var focusedButton
    private var configurationLocked: Bool { viewModel.isBuilding || viewModel.isUpdatingApp }
    /// Setup says Optional when the engine reads extracted folders: no red cross for a choice. Read from the engine's
    /// files when the page opens, never in the body.
    @State private var keysOptional = false

    var body: some View {
        OortSettingsGroup {
            SelenePanel(GameFoldersCopy.keysTitle,
                        info: L10n.text("Nintendo Switch cryptographic keys required to decrypt game packages (NSP/XCI). Arcane stores a private copy with mode 0600 permissions; key values are never displayed or logged."), infoRow: "prod.keys") {
                OortReadout(text: GameFoldersCopy.keysContents)
                OortFormatBadges(labels: GameFoldersCopy.keyBadges)
                HStack(spacing: SeleneTokens.Space.compact) {
                    Image(systemName: setup.isProdKeysValid ? "checkmark.circle.fill" : keysOptional ? "circle.dashed" : "xmark.octagon.fill")
                        .seleneFont(.text, .bold)
                        .foregroundColor(setup.isProdKeysValid ? SeleneTheme.success : keysOptional ? SeleneTheme.glyph : SeleneTheme.danger)
                    Text(setup.isProdKeysValid ? L10n.text("Keys imported")
                         : keysOptional ? L10n.text("Optional: no prod.keys imported") : L10n.text("No prod.keys imported"))
                        .seleneFont(.text, .semibold)
                        .foregroundColor(SeleneTheme.ink)
                    Spacer()
                    if !setup.isProdKeysValid {
                        Text(L10n.text("Choose your file once"))
                            .seleneFont(.text, .regular, design: .monospaced)
                            .foregroundColor(SeleneTheme.ink60)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                if let problem = keysProblem {
                    Text(problem)
                        .seleneFont(.text)
                        .foregroundColor(SeleneTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                } else if keysOptional, !setup.isProdKeysValid {
                    Text(L10n.text("Needed for NSP/XCI packages. Extracted folders do not use keys."))
                        .seleneFont(.text)
                        .foregroundColor(SeleneTheme.ink60)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let count = setup.keyGenerationCount {
                    Text(L10n.format("header_key present · %@ application key generations", [String(describing: count)]))
                        .seleneFont(.text, .regular, design: .monospaced)
                        .foregroundColor(SeleneTheme.success)
                }

                HStack(spacing: SeleneTokens.Space.line) {
                    Button(setup.isProdKeysValid ? L10n.text("Replace Key...") : L10n.text("Import Key...")) {
                        setup.selectProdKeysFile()
                    }
                    .buttonStyle(OortPressStyle())
                    .seleneFont(.text, .semibold)
                    .foregroundColor(SeleneTheme.glyph)
                    .seleneKeyRing(focusedRowTitle == "prod.keys" && focusedButton == 0)
                    .disabled(configurationLocked)
                    Button(L10n.text("Detect Ryujinx...")) { viewModel.selectRyujinxFolder() }
                        .buttonStyle(OortPressStyle())
                        .seleneFont(.text, .semibold)
                        .foregroundColor(SeleneTheme.glyph)
                        .seleneKeyRing(focusedRowTitle == "prod.keys" && focusedButton == 1)
                        .disabled(configurationLocked)
                    Spacer()
                }

                Text(L10n.text("The original file is untouched. The stored copy is mode 0600 and key values are never shown or logged."))
                    .seleneFont(.badge)
                    .foregroundColor(SeleneTheme.ink60)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .seleneRowFocus(focusedRowTitle == "prod.keys", radius: SeleneTheme.cardRadius)
        }
        .onAppear {
            keysOptional = setup.engineSourceCapabilities.extractedFolders
            publishActions()
        }
        .onChange(of: configurationLocked) { publishActions() }
    }

    /// Why the chosen file was refused, or what is wrong with the stored copy.
    private var keysProblem: String? {
        if let error = setup.keyImportError { return error }
        if case .invalid(let issue) = setup.localKeyStatus { return issue.message }
        return nil
    }

    private func publishActions() {
        onActions([
            .init(id: "keys", title: "prod.keys", isEnabled: !configurationLocked,
                  secondary: ("Detect Ryujinx...", { viewModel.selectRyujinxFolder() })) {
                setup.selectProdKeysFile()
            }
        ])
    }
}
