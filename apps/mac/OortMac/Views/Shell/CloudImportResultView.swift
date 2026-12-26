import SwiftUI
import OortLibrary

struct CloudImportResultView: View {
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization
    let result: CloudImportResult
    let note: String?
    @Binding var focused: Int
    let onBack: () -> Void
    let onRefresh: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.panel)) {
            HStack(spacing: canvas.u(SeleneTokens.Space.compact)) {
                MaterialIconView(.cloud, size: SeleneTokens.Space.control)
                    .foregroundStyle(SeleneTheme.statusCloud).accessibilityHidden(true)
                Text(L10n.text("Refresh results", context: localization))
                    .seleneFont(.screen, .semibold).accessibilityAddTraits(.isHeader)
            }
            Text(result.summary(context: localization)).seleneFont(.row).foregroundStyle(SeleneTheme.ink75)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: canvas.u(SeleneTokens.Space.compact)) {
                        ForEach(Array(result.rows.enumerated()), id: \.element.id) { index, item in
                            row(item, index: index).id(index)
                        }
                    }
                    .padding(canvas.u(SeleneTokens.Space.tight))
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: canvas.size.height / 2)
                .fixedSize(horizontal: false, vertical: true)
                .onAppear { scroll.scrollTo(focused) }
                .onChange(of: focused) { _, value in scroll.scrollTo(value) }
            }
            if let note {
                Text(verbatim: note).seleneFont(.text).foregroundStyle(SeleneTheme.ink75)
            }
        }
        .foregroundStyle(SeleneTheme.ink)
        .multilineTextAlignment(.leading)
        .modifier(SeleneDialogCard(width: SeleneTokens.Space.questionMeasure, cancelHint: HintItem(.b, "Back", action: onBack),
                                   scrollHint: result.rows.count > 1 ? HintItem(.vertical, "Browse") : nil,
                                   confirmHint: result.rows.indices.contains(focused) && result.rows[focused].canRefresh
                                       ? HintItem(.a, "Refresh", action: onRefresh) : nil))
        .accessibilityAction(.escape, onBack)
    }

    private func row(_ item: CloudImportResult.Row, index: Int) -> some View {
        let tone: Color? = if item.state.checked { SeleneTheme.statusOK }
            else if item.state == .unreadableFiles { SeleneTheme.danger }
            else if item.state.needsReview { SeleneTheme.untested }
            else { nil }
        let statusIcon: MaterialIcon = item.state.checked ? .done : item.state == .unreadableFiles ? .close : .info
        let icon: MaterialIcon = item.state.checked ? .cloudDone : item.state == .ambiguousFiles ? .folder : .cloud
        let name = Text(verbatim: item.name).seleneFont(.row, .semibold)
        let tag = OortTag(text: L10n.text(item.state.titleKey, context: localization), icon: statusIcon, tone: tone)
        return HStack(alignment: .firstTextBaseline, spacing: canvas.u(SeleneTokens.Space.control)) {
            MaterialIconView(icon, size: SeleneTokens.Space.medium)
                .foregroundStyle(SeleneTheme.statusCloud).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.hairline)) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: canvas.u(SeleneTokens.Space.compact)) {
                        name
                        tag
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.hairline)) {
                        name
                        tag
                    }
                }
                Text(L10n.text(item.detailKey, context: localization))
                    .seleneFont(.text).foregroundStyle(SeleneTheme.ink75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if item.canRefresh {
                SelenePillButton(title: "Refresh", minWidth: 0, height: SeleneTokens.Space.compactPillHeight,
                                 horizontalPadding: SeleneTokens.Space.medium,
                                 focused: false, action: onRefresh)
                    .accessibilityHint(item.name)
            }
        }
        .modifier(SeleneOptionRowSurface(focused: focused == index))
    }
}
