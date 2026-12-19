import SwiftUI

struct InfoRow: View {
    var icon: String?
    var label: String
    var value: String
    var sublabel: String?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.spacingMD) {
            if let icon, !typeSize.isAccessibilitySize {
                Image(systemName: icon)
                    .font(.subheadline)
                    .frame(width: 20)
                    .foregroundStyle(Theme.mutedForeground)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Theme.spacingXS) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        name.fixedSize()
                        Spacer(minLength: Theme.spacingSM)
                        metric.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: Theme.spacingXS) {
                        name
                        metric
                    }
                }
                if let sublabel {
                    Text(sublabel).font(.caption).foregroundStyle(Theme.mutedForeground)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private var name: some View {
        Text(label).font(.subheadline).foregroundStyle(Theme.mutedForeground)
    }

    private var metric: some View {
        Text(value).font(.body.weight(.medium).monospacedDigit()).foregroundStyle(Theme.foreground)
    }
}
