import OortLibrary
import SwiftUI

/// What a notice says, how its keys are reached, and the keys. The keys light only once they were asked for: the
/// screen keeps its focus until then, and takes it back as it was.
private struct NoticeLayout: View {
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization
    @ObservedObject private var controller = GameControllerService.shared
    @AccessibilityFocusState private var spoken: Int?
    let message: String
    let detail: String
    var badge: PromptButton? = nil
    var badgeKey: KeyCap? = nil
    let keys: [NoticeKey]
    let focus: Int?
    /// A removal that waits: the seconds left beside the key, and the bar that empties over the delay.
    var countdown: NoticeCountdown? = nil
    /// VoiceOver reads the words or the key: the countdown stops meanwhile.
    var onSpoken: ((Bool) -> Void)? = nil
    /// From the shortest to the longest message, in canvas units.
    var widths: ClosedRange<CGFloat> = SeleneTokens.Space.noticeWidthMin...SeleneTokens.Space.noticeWidthMax

    var body: some View {
        Group {
            if countdown != nil {
                content
                    .frame(width: canvas.u(SeleneTokens.Space.sidePanel))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                OortFitWidth(widths: canvas.u(widths.lowerBound)...canvas.u(widths.upperBound)) { content }
            }
        }
        .oortPanel(radius: canvas.u(SeleneTokens.Radius.badge), floats: true)
        .onChange(of: focus) { _, index in spoken = index }
        .onChange(of: spoken) { _, index in onSpoken?(index != nil) }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.control)) {
            HStack(spacing: canvas.u(SeleneTokens.Space.gap)) {
                if let badge { SelenePromptBadge(button: badge, keyboardOverride: badgeKey).accessibilityHidden(true) }
                // Read by VoiceOver, the words of a countdown stop it as its key does.
                if onSpoken == nil { words } else { words.accessibilityFocused($spoken, equals: Self.wordsIndex) }
                if let countdown {
                    // Changes once a second, without motion; VoiceOver hears the delay once, in the announcement.
                    Text(L10n.format("%@ s", [String(countdown.seconds)], context: localization))
                        .seleneFont(.row, .bold)
                        .monospacedDigit()
                        .foregroundColor(SeleneTheme.ink)
                        .accessibilityHidden(true)
                }
                // One key sits beside its words, several take the row below.
                if keys.count == 1 { key(0) }
            }
            if keys.count > 1 || focus == nil {
                HStack(spacing: canvas.u(SeleneTokens.Space.gap)) {
                    if keys.count > 1 {
                        ForEach(keys.indices, id: \.self) { key($0) }
                        Spacer(minLength: 0)
                    }
                    if focus == nil {
                        HStack(spacing: canvas.u(SeleneTokens.Space.gap)) {
                            SelenePromptBadge(button: .x, keyboardOverride: .symbol("arrow.right.to.line"))
                            Text(hint)
                                .seleneFont(.text)
                                .foregroundColor(SeleneTheme.ink75)
                        }
                        .accessibilityHidden(true)
                    }
                }
            }
            if let countdown, countdown.showsBar {
                // Empties in one linear stroke over the whole delay (4 units high).
                OortMeter(share: countdown.fraction, height: SeleneTokens.Space.hairline, track: SeleneTheme.ink15, fill: SeleneTheme.ink75)
                    // Linear, frame by frame from the timeline: the meter's own easing would lag behind the digit.
                    .transaction { $0.animation = nil }
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, canvas.u(SeleneTokens.Space.panel))
        .padding(.vertical, canvas.u(SeleneTokens.Space.control))
    }

    /// The place of the words for VoiceOver's focus, beside the keys' own.
    private static let wordsIndex = -1

    private var words: some View {
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.hairline)) {
            Text(message)
                .seleneFont(.text, .semibold)
                .foregroundColor(SeleneTheme.ink)
                .lineLimit(2)
            Text(detail)
                .seleneFont(.text)
                .foregroundColor(SeleneTheme.ink75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func key(_ index: Int) -> some View {
        OortButton(title: keys[index].title, focused: focus == index, preset: .compact, action: keys[index].press)
            .accessibilityHint(message)
            .accessibilityFocused($spoken, equals: index)
    }

    private var hint: String {
        let choose = L10n.text("Choose", context: localization)
        return controller.controllerInHand ? L10n.format("Hold: %@", [choose], context: localization) : choose
    }
}

struct NoticeKey {
    let title: String
    let press: () -> Void
}

/// The time left before a waiting gesture happens: whole seconds, and the share of the delay for the bar, which
/// Reduce motion leaves out.
struct NoticeCountdown: Equatable {
    let seconds: Int
    let fraction: Double
    var showsBar = true
}

/// The last reversible gesture and its Undo key. ⌘Z and Activity keep the way back after the notice leaves.
struct UndoNotice: View {
    @Environment(\.nxAppLocale) private var localization
    @ObservedObject private var controller = GameControllerService.shared
    let message: String
    var focus: Int? = nil
    var countdown: NoticeCountdown? = nil
    /// The countdown stands still while the player is on the notice, and says so.
    var paused = false
    var onSpoken: ((Bool) -> Void)? = nil
    let onUndo: () -> Void

    private var detail: String {
        if countdown != nil && paused { return L10n.text("Paused while you are on this notice.", context: localization) }
        return L10n.text(controller.controllerInHand ? "Undo: Activity center" : "Undo: ⌘Z or Activity center", context: localization)
    }

    var body: some View {
        NoticeLayout(message: message, detail: detail, keys: [.init(title: "Undo", press: onUndo)], focus: focus,
                     countdown: countdown, onSpoken: onSpoken)
    }
}

/// A shortcut told once. Got it, or no more tips; the same switch is in Settings → Controllers.
struct TipNotice: View {
    @Environment(\.nxAppLocale) private var localization
    let tip: Tip
    var focus: Int? = nil
    let onClose: () -> Void
    let onTurnOff: () -> Void

    var body: some View {
        NoticeLayout(message: L10n.text(tip.message, context: localization), detail: L10n.text(tip.detail, context: localization),
                   badge: tip == .search ? .ls : nil, badgeKey: .text("⌘F"),
                   keys: [.init(title: "Got it", press: onClose), .init(title: "No more tips", press: onTurnOff)], focus: focus,
                   widths: SeleneTokens.Space.tipWidthMin...SeleneTokens.Space.tipWidthMax)
    }
}

/// Its place: the session card's corner, below that card when both are there.
struct UndoNoticeLayer: View {
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization
    @Environment(\.seleneReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    let offers: UndoOffers
    let tips: Tips
    let isBlocked: Bool
    /// A game's Options show the way back made there, never a tip.
    var blocksTips = false
    let isBelowCard: Bool
    @Binding var focus: NoticeFocus
    let onUndo: () -> Void
    let onTurnOffTips: () -> Void
    /// A waiting removal's countdown stops while the player is on its notice, or while a screen covers it.
    var onPause: (Bool) -> Void = { _ in }
    @State private var hovered = false
    @State private var spoken = false

    /// What was just done comes before a tip.
    private var shownOffer: UndoOffers.Offer? { offers.isShown && !isBlocked ? offers.offer : nil }
    private var shownTip: Tip? { shownOffer == nil && !isBlocked && !blocksTips ? tips.shown : nil }
    private var shown: [String] { [shownOffer?.id.uuidString, shownTip?.rawValue].compactMap { $0 } }
    private var keyTitle: String {
        if shownOffer != nil { return "Undo" }
        return focus.index == 1 ? "No more tips" : "Got it"
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // A click anywhere else gives the screen back.
            if focus.isActive && !isBlocked {
                Color.clear.contentShape(Rectangle()).onTapGesture { focus.leave() }.accessibilityHidden(true)
            }
            card
                .onHover { hovered = $0 }
                .padding(.top, canvas.u(isBelowCard ? SeleneTokens.Space.toastTop * 2 + SeleneTokens.Space.panel : SeleneTokens.Space.toastTop))
                .padding(.trailing, canvas.u(SeleneTokens.Space.feature))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .overlay(alignment: .bottom) {
            if focus.isActive && !isBlocked {
                SeleneHintsBar(left: [HintItem(.b, "Back", action: { focus.leave() })],
                               right: [HintItem(.a, L10n.text(keyTitle, context: localization))], bottom: SeleneBottomScrim.hintsBottom)
            }
        }
        .animation(Motion.toast(reduceMotion), value: shown)
        // Read at one's own pace: it stays while it is chosen, under the pointer and with VoiceOver.
        .task(id: shown + [String(hovered || focus.isActive)]) {
            guard !shown.isEmpty, !hovered, !focus.isActive, !voiceOver else { return }
            try? await Task.sleep(for: .seconds(SeleneTokens.Motion.notice))
            guard !Task.isCancelled else { return }
            if let offer = shownOffer { offers.hide(offer.id) } else { tips.dismiss() }
        }
        .onChange(of: shown) {
            hovered = false
            spoken = false
            focus.leave()
        }
        // The offer too: one that replaces another under a screen stands still at once.
        .onChange(of: [offers.offer?.id.uuidString, String(holdsCountdown)], initial: true) { onPause(holdsCountdown) }
        .onChange(of: offers.offer?.id) {
            guard let offer = offers.offer else { return }
            if let countdown = offers.countdown {
                let delay = Duration.seconds(Int(countdown.total))
                    .formatted(.units(allowed: [.minutes, .seconds], width: .wide).locale(localization.formatLocale))
                // Once, not every second: « Solar Garden leaves your library in 10 seconds. Undo: Command Z. »
                AccessibilityNotification.Announcement(L10n.format("%@ in %@. Undo: Command Z.", [offer.message, delay],
                                                                   context: localization)).post()
            } else {
                announce([offer.message, "Undo: ⌘Z or Activity center"])
            }
        }
        .onChange(of: tips.shown) {
            guard let tip = tips.shown else { return }
            announce([tip.message, tip.detail])
        }
    }

    /// The time stands still while the player is on the notice (chosen with the controller or keyboard, under the
    /// pointer, or read), and while a screen covers it: nothing leaves before the player can see the time left.
    private var holdsCountdown: Bool {
        offers.countdown != nil && (isBlocked || hovered || focus.isActive || spoken)
    }

    private var card: some View {
        ZStack(alignment: .topTrailing) {
            if let offer = shownOffer, let countdown = offers.countdown {
                // The digit changes once a second; the bar empties in one stroke; both stop while paused.
                TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 30, paused: countdown.isPaused)) { context in
                    UndoNotice(message: offer.message, focus: focus.index,
                               countdown: NoticeCountdown(seconds: countdown.seconds(at: context.date),
                                                          fraction: countdown.total > 0 ? countdown.left(at: context.date) / countdown.total : 0,
                                                          showsBar: !reduceMotion),
                               // Not while it comes back from under a screen: nobody is on it yet.
                               paused: countdown.isPaused && holdsCountdown, onSpoken: { spoken = $0 }, onUndo: onUndo)
                }
                .id(offer.id)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: canvas.u(SeleneTokens.Space.panel))))
            } else if let offer = shownOffer {
                UndoNotice(message: offer.message, focus: focus.index, onUndo: onUndo)
                    .id(offer.id)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: canvas.u(SeleneTokens.Space.panel))))
            } else if let tip = shownTip {
                TipNotice(tip: tip, focus: focus.index, onClose: tips.dismiss, onTurnOff: onTurnOffTips)
                    .transition(.opacity)
            }
        }
    }

    private func announce(_ keys: [String]) {
        AccessibilityNotification.Announcement(keys.map { L10n.text($0, context: localization) }.joined(separator: ". ")).post()
    }
}
