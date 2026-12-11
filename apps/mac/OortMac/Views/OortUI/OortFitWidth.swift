import SwiftUI

/// As wide as its content wants, between two widths (TAILLES-ET-DENSITE T1): a short sentence gives a narrow card, a
/// long one wraps at the widest. Its height follows the width it got.
struct OortFitWidth: Layout {
    let widths: ClosedRange<CGFloat>

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let width = fitted(content, proposal)
        return CGSize(width: width, height: content.sizeThatFits(.init(width: width, height: nil)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(width: bounds.width, height: bounds.height))
    }

    private func fitted(_ content: LayoutSubview, _ proposal: ProposedViewSize) -> CGFloat {
        let widest = min(widths.upperBound, proposal.width ?? widths.upperBound)
        return min(max(content.sizeThatFits(.unspecified).width, widths.lowerBound), max(widest, widths.lowerBound))
    }
}
