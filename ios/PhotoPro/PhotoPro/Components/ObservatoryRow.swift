import SwiftUI

/// A measured value in the overview, with room for larger type and longer time formats.
struct ObservatoryRow: View {
    private let title: String
    private let value: String
    private let symbol: String
    private let accent: Color
    private let note: String?
    private let compact: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, value: String, symbol: String, accent: Color, note: String? = nil, compact: Bool = false) {
        self.title = title
        self.value = value
        self.symbol = symbol
        self.accent = accent
        self.note = note
        self.compact = compact
    }

    var body: some View {
        HStack(spacing: Theme.spacingMD) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: symbol)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(accent)
                    .frame(width: 21)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: Theme.spacingXS) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.spacingSM) {
                        label.fixedSize()
                        Spacer(minLength: 0)
                        metric.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: Theme.spacingXS) {
                        label
                        metric
                    }
                }
                if let note {
                    Text(note)
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, compact ? Theme.spacingXS : Theme.spacingSM)
        .frame(minHeight: compact ? 44 : 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var label: some View {
        Text(title).font(.subheadline).foregroundStyle(Theme.primary)
    }

    private var metric: some View {
        Text(value).font(.callout.weight(.medium).monospacedDigit()).foregroundStyle(Theme.foreground)
    }
}

struct ObservatoryDivider: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 0.6)
            .padding(.leading, typeSize.isAccessibilitySize ? 0 : 33)
            .accessibilityHidden(true)
    }
}

extension View {
    func observatoryPanel(inset: CGFloat = 17) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radiusXL, style: .continuous)
        return padding(.horizontal, inset)
            .padding(.vertical, Theme.spacingXS)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: shape)
            .overlay(shape.strokeBorder(Theme.foreground.opacity(0.048)).allowsHitTesting(false))
    }
}
