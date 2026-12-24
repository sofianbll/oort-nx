import SwiftUI
import OortLibrary

/// Which pill of a confirmation dialog has focus.
enum SeleneConfirmButton: Hashable {
    case cancel
    case confirm

    static let left = Self.cancel
    static let right = Self.confirm
    static let ordered = [left, right]
}

/// Selene's confirmation card (its dialogs: a 640u card, centred title and text,
/// the action bar: the way back on the left, the answer on the right). Cancel is the focused pill by default, so a stray A keeps the item.
/// The caller owns input: it moves `focus` with Left/Right or hover, and acts on
/// the two closures. Reused by Game options now and by later confirmations.
struct SeleneConfirmDialog<Detail: View>: View {
    @Environment(\.seleneCanvas) private var canvas

    let title: String
    let message: String
    let confirmTitle: String
    var cancelTitle: String? = "Cancel"
    var confirmEnabled = true
    var highlightsPills = true
    /// The detail is longer than its frame: the hints say that up and down scroll it.
    var scrolls = false
    var warningIcon = false
    /// Use danger text, never the filled default appearance. In a pair this stays to the right of Back.
    var destructive = false
    var stackPairOnOverflow = false
    @Binding var focus: SeleneConfirmButton
    let onCancel: () -> Void
    let onConfirm: () -> Void
    @ViewBuilder var detailContent: () -> Detail

    var body: some View {
        VStack(spacing: 0) {
            if warningIcon {
                Image(systemName: "exclamationmark.triangle")
                    .seleneFont(.heading)
                    .foregroundStyle(SeleneTheme.danger)
                    .frame(width: canvas.u(68), height: canvas.u(68))
                    .background(Circle().fill(SeleneTheme.danger.opacity(SeleneTokens.Alpha.soft)))
                    .padding(.bottom, canvas.u(SeleneTokens.Space.panel))
                    .accessibilityHidden(true)
            }
            Text(L10n.text(title))
                .seleneFont(.screen, .semibold)
                .foregroundColor(SeleneTheme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .seleneFont(.row)
                .foregroundColor(SeleneTheme.ink75)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, canvas.u(SeleneTokens.Space.line))
            detailContent()
            OortActionBar(actions: keys, focused: highlightsPills ? AnyHashable(focus) : nil,
                          stackPairOnOverflow: stackPairOnOverflow) { id in
                if let button = id.base as? SeleneConfirmButton { focus = button }
            }
            .padding(.top, canvas.u(SeleneTokens.Space.dialogActionGap))
        }
        .modifier(SeleneDialogCard(width: SeleneDialogCard.readingWidth, inset: SeleneTokens.Space.dialogCardInset,
                                   cancelHint: cancelTitle.map { HintItem(.b, $0, action: onCancel) },
                                   scrollHint: scrolls ? HintItem(.vertical, "Scroll") : nil,
                                   confirmHint: confirmEnabled || cancelTitle != nil ? HintItem(.a, "Select") : nil,
                                   fitsHintsBelowContent: stackPairOnOverflow))
    }

    private var keys: [OortActionBar.Action] {
        SeleneConfirmButton.ordered.compactMap { button in
            button == .cancel
                ? cancelTitle.map { .init(id: button, title: $0, role: .back, perform: onCancel) }
                : .init(id: button, title: confirmTitle, role: destructive ? .destructive : .primary, enabled: confirmEnabled, perform: onConfirm)
        }
    }
}

extension SeleneConfirmDialog where Detail == SeleneDialogNotes {
    static func discardSelectedSources(focus: Binding<SeleneConfirmButton>,
                                       onCancel: @escaping () -> Void, onConfirm: @escaping () -> Void) -> Self {
        Self(title: L10n.text("Discard selected sources?"), message: L10n.text("The files on disk are not changed."),
             confirmTitle: L10n.text("Discard"), cancelTitle: L10n.text("Keep editing"),
             destructive: true, stackPairOnOverflow: true, focus: focus, onCancel: onCancel, onConfirm: onConfirm)
    }

    init(title: String, message: String, confirmTitle: String, cancelTitle: String? = "Cancel",
         detail: String? = nil, warningIcon: Bool = false, destructive: Bool = false, stackPairOnOverflow: Bool = false,
         focus: Binding<SeleneConfirmButton>,
         onCancel: @escaping () -> Void, onConfirm: @escaping () -> Void) {
        self.init(title: title, message: message, confirmTitle: confirmTitle, cancelTitle: cancelTitle,
                  warningIcon: warningIcon, destructive: destructive, stackPairOnOverflow: stackPairOnOverflow,
                  focus: focus, onCancel: onCancel, onConfirm: onConfirm) {
            SeleneDialogNotes(detail: detail)
        }
    }
}

/// Plain release notes keep their own scrolling text layout: as tall as they are, up to 260u, then they scroll.
struct SeleneDialogNotes: View {
    @Environment(\.seleneCanvas) private var canvas
    let detail: String?
    var scrollRequest = 0
    var plainText = false
    var showsScrollIndicator = false
    var onPointerScroll: (Int) -> Void = { _ in }
    /// Release notes only: how many line heights `scrollRequest` can go down, 0 when everything shows.
    var onScrollEnd: (Int) -> Void = { _ in }
    @Environment(\.seleneReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var position = ScrollPosition(edge: .top)
    @State private var extent = Extent(offset: 0, hidden: 0, total: 0)

    private struct Extent: Equatable {
        let offset: CGFloat
        let hidden: CGFloat
        let total: CGFloat
    }

    /// As tall as its content, up to `height`, where `frame(maxHeight:)` would stretch short notes to it.
    private struct UpTo: Layout {
        let height: CGFloat

        private func limited(_ proposal: ProposedViewSize) -> ProposedViewSize {
            .init(width: proposal.width, height: min(proposal.height ?? height, height))
        }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            subviews.first?.sizeThatFits(limited(proposal)) ?? .zero
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: limited(proposal))
        }
    }

    private var lineHeight: CGFloat { canvas.u(SeleneTokens.Text.text.rawValue * SeleneTokens.Leading.body + SeleneTokens.Space.badge) }

    var body: some View {
        if let detail, !detail.isEmpty {
            let lines = ReleaseNotesLayout.lines(detail)
            Group {
                if plainText {
                    let preview = noteLines(Array(lines.prefix(5)))
                    Group {
                        if lines.count <= 5 {
                            preview
                        } else {
                            preview.hidden().accessibilityHidden(true)
                                .overlay { scrollingLines(lines) }
                        }
                    }
                    .padding(canvas.u(SeleneTokens.Space.medium))
                } else {
                    UpTo(height: canvas.u(260)) {
                        ViewThatFits(in: .vertical) {
                            noteLines(lines).padding(canvas.u(SeleneTokens.Space.medium)).onAppear { onScrollEnd(0) }
                            scrollingNotes(lines)
                        }
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: canvas.u(SeleneTokens.Radius.badge), style: .continuous)
                    .fill(SeleneTheme.glassLight)
            )
            .padding(.top, canvas.u(SeleneTokens.Space.panel))
        }
    }

    private func scrollingLines(_ lines: [ReleaseNotesLayout.Line]) -> some View {
        ScrollViewReader { proxy in
            ScrollView { noteLines(lines) }
                .onChange(of: scrollRequest) { _, index in
                    withAnimation(reduceMotion ? nil : SeleneTheme.quick) { proxy.scrollTo(index, anchor: .top) }
                }
        }
    }

    private func scrollingNotes(_ lines: [ReleaseNotesLayout.Line]) -> some View {
        ScrollView { noteLines(lines).padding(canvas.u(SeleneTokens.Space.medium)) }
            .scrollIndicators(showsScrollIndicator ? .hidden : .automatic)
            .scrollPosition($position)
            .onScrollGeometryChange(for: Extent.self) { scroll in
                let hidden = max(0, scroll.contentSize.height - scroll.containerSize.height)
                return Extent(offset: min(hidden, max(0, scroll.visibleRect.minY)), hidden: hidden,
                              total: scroll.contentSize.height)
            } action: { _, current in
                if extent.hidden != current.hidden {
                    onScrollEnd(Int((current.hidden / lineHeight).rounded(.up)))
                }
                extent = current
                if showsScrollIndicator && position.isPositionedByUser {
                    let line = Int((current.offset / lineHeight).rounded(.up))
                    if line != scrollRequest { onPointerScroll(line) }
                }
            }
            .verticalEdgeFade(edges: extent.offset < extent.hidden - 1 && contrast == .standard ? .bottom : [])
            .overlay(alignment: .trailing) {
                if showsScrollIndicator && extent.hidden > 0 { scrollIndicator }
            }
            .onChange(of: scrollRequest) { _, request in
                if showsScrollIndicator && request == Int((extent.offset / lineHeight).rounded(.up)) { return }
                withAnimation(reduceMotion ? nil : SeleneTheme.quick) {
                    position.scrollTo(y: min(CGFloat(request) * lineHeight, extent.hidden))
                }
            }
    }

    private var scrollIndicator: some View {
        GeometryReader { track in
            let height = track.size.height
            let thumb = min(height, max(canvas.u(SeleneTokens.Space.control), height * (1 - extent.hidden / extent.total)))
            let travel = max(1, height - thumb)
            ZStack(alignment: .top) {
                Capsule().fill(SeleneTheme.ink25)
                Capsule().fill(SeleneTheme.glyph)
                    .frame(height: thumb)
                    .offset(y: travel * extent.offset / extent.hidden)
            }
            .frame(width: canvas.u(SeleneTokens.Space.tight))
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let fraction = min(1, max(0, (drag.location.y - thumb / 2) / travel))
                onPointerScroll(Int((fraction * extent.hidden / lineHeight).rounded(.up)))
            })
        }
        .frame(width: canvas.u(SeleneTokens.Space.panel))
        .padding(.vertical, canvas.u(SeleneTokens.Space.small))
        .accessibilityHidden(true)
    }

    private func noteLines(_ lines: [ReleaseNotesLayout.Line]) -> some View {
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.badge)) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                noteLine(line, first: index == 0).id(index)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Headings in bold, items with a dot and a hanging indent, blank lines as spacing only.
    @ViewBuilder
    private func noteLine(_ line: ReleaseNotesLayout.Line, first: Bool) -> some View {
        switch line.kind {
        case .heading:
            Text(line.text)
                .seleneFont(.text, .semibold)
                .foregroundColor(SeleneTheme.ink)
                .padding(.top, first ? 0 : canvas.u(10))
                .accessibilityAddTraits(.isHeader)
        case .item:
            HStack(alignment: .firstTextBaseline, spacing: canvas.u(SeleneTokens.Space.gap)) {
                Circle()
                    .fill(SeleneTheme.glyph)
                    .frame(width: canvas.u(5), height: canvas.u(5))
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + canvas.u(1) }
                    .accessibilityHidden(true)
                inline(line.text)
                    .seleneFont(.text)
                    .foregroundColor(SeleneTheme.ink82)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, canvas.u(SeleneTokens.Space.seam))
        case .text:
            inline(line.text)
                .seleneFont(.text)
                .foregroundColor(SeleneTheme.ink75)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        case .blank:
            Color.clear.frame(height: canvas.u(2))
        }
    }

    /// Bold and code inside a line, as GitHub shows them.
    private func inline(_ text: String) -> Text {
        if plainText { return Text(verbatim: text) }
        return Self.inlineMarkdown(text)
    }

    static func inlineMarkdown(_ text: String) -> Text {
        // ignored: when a release line has bad Markdown, keep its readable text
        return Text((try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
             ?? AttributedString(text))
    }
}

/// A brief completion message in the same glass card as Selene's dialogs.
struct SeleneSuccessNotice: View {
    @Environment(\.seleneCanvas) private var canvas
    let title: String
    var message: String? = nil

    var body: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: canvas.u(SeleneTokens.Text.heading.rawValue), weight: .light))
                .foregroundColor(SeleneTheme.ink75)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.tight)) {
                Text(L10n.text(title))
                    .seleneFont(.heading, .semibold)
                    .foregroundColor(SeleneTheme.ink)
                if let message {
                    Text(message)
                        .seleneFont(.row)
                        .foregroundColor(SeleneTheme.ink75)
                }
            }
        }
        .modifier(SeleneDialogCard(width: SeleneDialogCard.readingWidth, inset: SeleneTokens.Space.dialogCardInset))
        .accessibilityElement(children: .combine)
    }
}

/// Selene's dialog card: glass, a hairline and a deep shadow; nil lets a wide choice row size the card. A panel that
/// holds a list instead of a question keeps the narrower `dialogInset`.
struct SeleneDialogCard: ViewModifier {
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.seleneShowButtonHints) private var showHints
    static let readingWidth = SeleneTokens.Space.dialogTextMeasure + 2 * SeleneTokens.Space.dialogCardInset
    var width: CGFloat? = 640
    var inset = SeleneTokens.Space.dialogInset
    var cancelHint: HintItem? = nil
    var scrollHint: HintItem? = nil
    var confirmHint: HintItem? = nil
    var fitsHintsBelowContent = false

    func body(content: Content) -> some View {
        let hasHints = showHints && (cancelHint != nil || confirmHint != nil)
        let insetContent = content
            .multilineTextAlignment(.center)
            .padding([.leading, .top, .trailing], canvas.u(inset))
        return Group {
            if hasHints && fitsHintsBelowContent {
                VStack(spacing: canvas.u(SeleneTokens.Space.dialogActionGap)) {
                    insetContent
                    hints.fixedSize(horizontal: false, vertical: true)
                        #if DEBUG
                        .oortProbeFrame("dialogHints")
                        #endif
                }
            } else {
                insetContent.padding(.bottom, canvas.u(hasHints ? SeleneTokens.Space.dialogHintsClearance : SeleneTokens.Space.pillInset))
            }
        }
            .frame(width: width.map(canvas.u))
            .oortPanel(radius: canvas.u(SeleneTokens.Radius.dialog), floats: true)
            .overlay(alignment: .bottom) {
                if hasHints && !fitsHintsBelowContent {
                    hints
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: canvas.u(SeleneTokens.Radius.dialog), style: .continuous))
            .shadow(color: SeleneTheme.artShade.opacity(SeleneTokens.Effect.dialogShadowOpacity),
                    radius: canvas.u(SeleneTokens.Effect.dialogShadowRadius))
            .environment(\.seleneMinimumFont, 12)
    }

    @ViewBuilder private var hints: some View {
        if scrollHint != nil {
            // The scroll hint gives way where three of them would wrap over the buttons.
            ViewThatFits(in: .horizontal) {
                hintsBar([cancelHint, scrollHint])
                hintsBar([cancelHint])
            }
        } else {
            hintsBar([cancelHint])
        }
    }

    private func hintsBar(_ left: [HintItem?]) -> SeleneHintsBar {
        SeleneHintsBar(left: left.compactMap { $0 }, right: [confirmHint].compactMap { $0 },
                       bottom: SeleneTokens.Space.control, leftInset: 0)
    }
}

/// The same card with one key per choice, in the order they are drawn: what erases apart on the far left, the way
/// back, then the main answer last on the right. The caller owns input: it moves `focus` with arrows or hover and
/// acts on `onChoose` (the choice's index); B and a click outside are the caller's cancel.
struct SeleneChoiceDialog: View {
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.screenTrace) private var trace

    let title: String
    let message: String
    var blocks: [SettingsNotice.Block] = []
    let choices: [String]
    @Binding var focus: Int
    var cancelIndex: Int? = nil
    /// The choices that delete, replace or end something.
    var destructive: Set<Int> = []
    var answerRoles: [ActionBarRole]? = nil
    /// What B says when no choice is the way back.
    var backTitle = "Cancel"
    /// A list of things to pick, one a line, the way back at the bottom.
    var list = false
    var details: [String: String] = [:]
    var notes: String? = nil
    var notesScrollRequest = 0
    var onCancel: (() -> Void)? = nil
    let onChoose: (Int) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            card.fixedSize(horizontal: true, vertical: false).modifier(dialogCard(width: nil))
            card.modifier(dialogCard(width: usesReadingInset ? SeleneDialogCard.readingWidth : SeleneTokens.Space.questionMeasure))
        }
        // Its title and message, then its keys (SelenePillButton) in drawing order.
        .screenTrace(trace, [.init(kind: .question, text: L10n.text(title), about: message.isEmpty ? nil : message)])
    }

    private func dialogCard(width: CGFloat?) -> SeleneDialogCard {
        SeleneDialogCard(width: width,
            inset: usesReadingInset ? SeleneTokens.Space.dialogCardInset : SeleneTokens.Space.dialogInset,
            cancelHint: onCancel.map { HintItem(.b, backWords, action: $0) },
            confirmHint: choices.indices.contains { $0 != cancelIndex }
                ? HintItem(.a, "Select", action: { onChoose(focus) }) : nil)
    }

    private var usesReadingInset: Bool { blocks.isEmpty && !list && notes == nil }

    /// The hint says the key's own words.
    private var backWords: String { choices.count == 1 ? choices[0] : cancelIndex.map { choices[$0] } ?? backTitle }

    private var card: some View {
        let textWidth = canvas.u(blocks.isEmpty ? SeleneTokens.Space.dialogTextMeasure
                                 : SeleneTokens.Space.questionMeasure - 2 * SeleneTokens.Space.dialogInset)
        return VStack(spacing: 0) {
            Text(L10n.text(title))
                .seleneFont(.screen, .semibold)
                .foregroundColor(SeleneTheme.ink)
                .multilineTextAlignment(blocks.isEmpty ? .center : .leading)
                .frame(width: textWidth, alignment: blocks.isEmpty ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
            if blocks.isEmpty {
                Text(message)
                    .seleneFont(.row)
                    .foregroundColor(SeleneTheme.ink75)
                    .frame(width: textWidth)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, canvas.u(SeleneTokens.Space.line))
            } else {
                structuredBody.frame(width: textWidth, alignment: .leading)
                    .padding(.top, canvas.u(SeleneTokens.Space.line))
            }
            SeleneDialogNotes(detail: notes, scrollRequest: notesScrollRequest, plainText: true)
                .frame(width: textWidth)
            OortActionBar(actions: keys, focused: focus, stacked: list || ActionBarOrder.isStacked(count: choices.count)) { id in
                if let index = id.base as? Int { focus = index }
            }
            .padding(.top, canvas.u(SeleneTokens.Space.dialogActionGap))
        }
    }

    private var structuredBody: some View {
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.line)) {
            ForEach(blocks.indices, id: \.self) { index in
                switch blocks[index] {
                case .paragraph(let value): Text(verbatim: value)
                case .list(let items):
                    VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.compact)) {
                        ForEach(items.indices, id: \.self) { item in
                            HStack(alignment: .firstTextBaseline, spacing: canvas.u(SeleneTokens.Space.compact)) {
                                Text(verbatim: "•").accessibilityHidden(true)
                                Text(verbatim: items[item])
                            }
                        }
                    }
                }
            }
        }
        .seleneFont(.row)
        .foregroundColor(SeleneTheme.ink75)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var keys: [OortActionBar.Action] {
        choices.enumerated().map { index, choice in
            let main = choices.indices.last { $0 != cancelIndex && !destructive.contains($0) }
            let role = answerRoles?[index] ?? (destructive.contains(index) ? .destructive : choices.count == 1 ? .primary
                : index == cancelIndex ? .back : index == main && !list ? .primary : .secondary)
            return .init(id: index, title: choice, role: role, detail: details[choice]) { onChoose(index) }
        }
    }
}

extension SeleneChoiceDialog {
    /// Adapt layout slots to stable answers at the view boundary. Callers never dispatch on a slot.
    init<ID>(title: String, message: String, blocks: [SettingsNotice.Block] = [], answers: [DialogAnswer<ID>], focus: Binding<ID>,
             backTitle: String = "Cancel", list: Bool = false, details: [String: String] = [:],
             notes: String? = nil, notesScrollRequest: Int = 0, onCancel: (() -> Void)? = nil,
             onAnswer: @escaping (ID) -> Void) {
        let order = list ? ActionBarOrder.stacked(answers, role: \.role) : ActionBarOrder.dialog(answers, role: \.role)
        self.init(title: title, message: message, blocks: blocks, choices: order.map(\.title),
                  focus: Binding(get: { order.firstIndex { $0.id == focus.wrappedValue } ?? -1 },
                                 set: { if order.indices.contains($0) { focus.wrappedValue = order[$0].id } }),
                  cancelIndex: order.firstIndex { $0.role == .back },
                  destructive: Set(order.indices.filter { order[$0].role == .destructive }),
                  answerRoles: order.map(\.role),
                  backTitle: backTitle, list: list, details: details, notes: notes,
                  notesScrollRequest: notesScrollRequest, onCancel: onCancel,
                  onChoose: { if order.indices.contains($0) { onAnswer(order[$0].id) } })
    }
}
