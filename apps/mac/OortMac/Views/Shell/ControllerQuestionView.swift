import OortLibrary
import SwiftUI

/// « Who is playing with this controller? », when a controller connects beside another one or from « Change player »;
/// under each name, the number that answer gives.
struct ControllerQuestionView: View {
    @ObservedObject var model: ControllerQuestionModel
    var live: (String) -> ControllerLive = { GameControllerService.shared.live(for: $0) }
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization
    @Environment(\.seleneReduceMotion) private var reduceMotion
    @State private var hover = SeleneHoverFocus()
    @State private var fadingEdges: Edge.Set = []

    var body: some View {
        let step = model.step
        ZStack {
            if case .create(let draft) = step {
                ProfileEditorView(profile: draft, games: [], isNew: true, nameOnly: true, pad: editorPad,
                                  onCancel: model.back, onSave: model.create)
            } else {
                question.seleneOverlayOwnership(step == .choose)
                if case .unlock(let profile) = step {
                    SeleneOverlay(style: .profileRemoval, onOutside: model.back) {
                        ProfilePINDialog(title: "Unlock profile", onCancel: model.back, onPIN: model.submitPIN)
                            .id(profile.id)
                    }
                }
            }
        }
        .animation(Motion.overlay(reduceMotion), value: step)
        // The step on screen: the press that closes a dialog does not also answer the question under it.
        .onReceive(NotificationCenter.default.publisher(for: .nxProfileInput)) { note in
            if step == .choose, let action = note.object as? GamepadAction { model.handle(action) }
        }
    }

    private var editorPad: ProfileEditorView.Pad? {
        guard let pad = model.pad, let number = model.number else { return nil }
        return .init(number: number, kind: .init(brand: pad.kind, name: pad.name ?? ""), live: live(pad.id))
    }

    private var question: some View {
        SeleneOverlay(style: .dialog, onOutside: model.back) {
            card.frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    SeleneHintsBar(left: [HintItem(.b, "Later", action: model.back)],
                                   right: [HintItem(.a, "Choose") { model.choose(model.focus) }])
                }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.large)) {
            if model.isAboutKeyboard { keyboardHeader } else if let pad = model.pad { header(pad) }
            Text(L10n.text(model.isAboutKeyboard ? "Who is playing on the keyboard?" : "Who is playing with this controller?",
                           context: localization))
                .seleneFont(.screen, .semibold)
                .accessibilityAddTraits(.isHeader)
            tiles
            if let note = model.message ?? (model.isOnDemand ? nil : "To stop asking, go to Settings › Controllers.") {
                Text(L10n.text(note, context: localization))
                    .seleneFont(.text)
                    .foregroundStyle(model.message == nil ? SeleneTheme.ink60 : SeleneTheme.dangerText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(SeleneTheme.ink)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SeleneDialogCard(width: SeleneTokens.Space.settingsMeasure))
        .accessibilityElement(children: .contain)
        .onChange(of: model.message) { _, message in
            if let message { AccessibilityNotification.Announcement(L10n.text(message, context: localization)).post() }
        }
    }

    private func header(_ pad: ConnectedController) -> some View {
        let name = pad.name ?? L10n.text("Gamepad", context: localization)
        return HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
            OortControllerView(live: live(pad.id), kind: .init(brand: pad.kind, name: name),
                               width: OortPersonTile.face)
            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.compact)) {
                headline(name)
                HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
                    if let link = pad.transport {
                        Text(verbatim: link == .bluetooth ? "Bluetooth" : "USB")
                            .seleneFont(.badge, .semibold)
                            .foregroundStyle(SeleneTheme.ink75)
                    }
                    if let level = pad.status.batteryLevel {
                        OortPowerBadge(power: .battery(level, charging: pad.status.isCharging), link: nil)
                    }
                }
            }
        }
    }

    private var keyboardHeader: some View {
        let mac = MacKeyboardLayout.current
        return HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
            OortMacKeyboardDrawing(rows: GameKeys.rows.map { row in row.map { (mac.name($0), GameKeys.all.contains($0)) } },
                                   width: SeleneTokens.Space.keyboardBannerDrawing)
            headline(L10n.format("Mac keyboard · %@", [mac.family.title], context: localization))
        }
    }

    private func headline(_ name: String) -> some View {
        Text(verbatim: name).seleneFont(.row, .semibold).lineLimit(1)
    }

    /// Centered; a longer row than the card scrolls and fades at the edge that hides somebody.
    private var tiles: some View {
        let row = HStack(alignment: .top, spacing: canvas.u(SeleneTokens.Space.large)) {
            ForEach(model.choices, id: \.self) { tile($0).id($0) }
        }
        .padding(canvas.u(SeleneTokens.Space.medium))
        return ViewThatFits(in: .horizontal) {
            row
            ScrollViewReader { scroll in
                ScrollView(.horizontal) { row }
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: Edge.Set.self) { scroll in
                    var edges: Edge.Set = []
                    if scroll.visibleRect.minX > 0.5 { edges.insert(.leading) }
                    if scroll.visibleRect.maxX < scroll.contentSize.width - 0.5 { edges.insert(.trailing) }
                    return edges
                } action: { _, edges in
                    fadingEdges = edges
                }
                .horizontalEdgeFade(edges: fadingEdges)
                .onChange(of: model.focus, initial: true) { _, focus in scroll.scrollTo(focus, anchor: .center) }
            }
        }
        // The portrait, its name and its note, with room for the ring.
        .frame(maxWidth: .infinity)
        .frame(height: canvas.u(OortPersonTile.face + SeleneTokens.Space.profileKeypadKey + 2 * SeleneTokens.Space.medium))
        .padding(.horizontal, -canvas.u(SeleneTokens.Space.medium))
        .padding(.vertical, -canvas.u(SeleneTokens.Space.small))
    }

    private func tile(_ choice: ControllerQuestionModel.Choice) -> some View {
        let focused = model.focus == choice, free = model.isFree(choice)
        let profile: LocalProfile? = if case .profile(let id) = choice { model.profiles.first { $0.id == id } } else { nil }
        let title: String, note: String?
        switch choice {
        case .profile(let id):
            title = profile?.name ?? ""
            note = model.number(of: .profile(id)).map { L10n.format("Player %lld", [$0], context: localization) }
        case .newProfile:
            title = L10n.text("New profile", context: localization)
            note = L10n.text("New profile: name only", context: localization)
        case .guest:
            title = L10n.text("Guest", context: localization)
            note = L10n.text("Nothing kept", context: localization)
        }
        return Button { model.choose(choice) } label: {
            OortPersonTile(profile: profile, symbol: choice == .guest ? "person.fill.questionmark" : "plus",
                           title: title, note: note, focused: focused, full: !free)
        }
        .buttonStyle(OortPressStyle())
        .disabled(!free || model.saving)
        .onHover { if hover.moved($0) { model.point(at: choice) } }
        .accessibilityLabel([title, note].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(focused ? .isSelected : [])
    }
}
