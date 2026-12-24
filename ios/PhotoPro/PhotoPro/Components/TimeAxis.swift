import SwiftUI

/// Places labels under their time on a chart of the same width. A label moves only as far as it
/// takes to stay inside and clear of the next one. The labels must be in order of time.
struct TimeAxis: Layout {
    var spacing: CGFloat = 8

    fileprivate struct Share: LayoutValueKey {
        static let defaultValue = 0.0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, sizes.count - 1))
        return CGSize(width: proposal.width ?? natural, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let origins = Self.origins(shares: subviews.map { $0[Share.self] }, widths: widths, in: bounds.width, spacing: spacing)
        for (view, x) in zip(subviews, origins) {
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY), proposal: .unspecified)
        }
    }

    /// The left edges of the labels.
    static func origins(shares: [Double], widths: [CGFloat], in width: CGFloat, spacing: CGFloat) -> [CGFloat] {
        var origins: [CGFloat] = zip(shares, widths).map { width * CGFloat($0) - $1 / 2 }
        var free: CGFloat = 0
        for index in origins.indices {
            origins[index] = max(origins[index], free)
            free = origins[index] + widths[index] + spacing
        }
        var limit = width
        for index in origins.indices.reversed() {
            origins[index] = min(origins[index], limit - widths[index])
            limit = origins[index] - spacing
        }
        return origins
    }
}

extension View {
    /// Where the label belongs on a `TimeAxis`, from 0 to 1.
    func timeShare(_ share: Double) -> some View {
        layoutValue(key: TimeAxis.Share.self, value: share)
    }
}
