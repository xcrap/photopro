import ActivityKit
import SwiftUI
import WidgetKit

/// The golden hour countdown on the Lock Screen and in the Dynamic Island.
struct GoldenHourActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GoldenHourAttributes.self) { context in
            LockScreenCountdown(moment: GoldenHourMoment(context))
                .padding(Theme.spacingLG)
                .activityBackgroundTint(Theme.background.opacity(0.85))
                .activitySystemActionForegroundColor(Theme.foreground)
                .environment(\.colorScheme, .dark)
        } dynamicIsland: { context in
            let moment = GoldenHourMoment(context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(moment.golden.title, systemImage: moment.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.sunAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.leading, Theme.spacingXS)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(moment.placeName)
                        .privacySensitive()
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
                        .padding(.trailing, Theme.spacingXS)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: Theme.spacingSM) {
                        CountdownLine(moment: moment)
                        GoldenHourBar(moment: moment)
                    }
                    .padding(.horizontal, Theme.spacingXS)
                }
            } compactLeading: {
                Image(systemName: moment.symbol).foregroundStyle(Theme.sunAccent)
            } compactTrailing: {
                CountdownText(moment: moment, alignment: .trailing)
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.sunAccent)
                    .frame(width: 50)
            } minimal: {
                Image(systemName: moment.symbol).foregroundStyle(Theme.sunAccent)
            }
            .keylineTint(Theme.sunAccent)
        }
    }
}

/// The countdown at the instant iOS draws it.
private struct GoldenHourMoment {
    enum Phase { case before, during, over }

    let placeName: String
    let golden: GoldenHour
    let appears: Date
    let phase: Phase
    let now = Date.now
    private let attributes: GoldenHourAttributes

    init(_ context: ActivityViewContext<GoldenHourAttributes>) {
        attributes = context.attributes
        // A countdown scheduled before the update can still contain a coordinate label.
        placeName = SavedLocation.publicName(context.attributes.placeName)
        golden = context.state.golden
        appears = context.state.appears
        // iOS draws it again when it goes stale, which can be a moment early.
        phase = now >= golden.end ? .over : now >= golden.start || context.isStale ? .during : .before
    }

    var symbol: String { golden.isMorning ? "sunrise.fill" : "sunset.fill" }

    /// What the digits count to.
    var goal: Date { phase == .before ? golden.start : golden.end }

    func time(_ date: Date) -> String {
        Formatting.formatTime(date, format: attributes.timeFormat, timeZone: attributes.timeZone)
    }
}

/// Counts down by itself, without another drawing.
private struct CountdownText: View {
    let moment: GoldenHourMoment
    var alignment = TextAlignment.leading

    var body: some View {
        Text(timerInterval: min(moment.now, moment.goal)...moment.goal, countsDown: true)
            .monospacedDigit()
            .multilineTextAlignment(alignment)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

private struct CountdownLine: View {
    let moment: GoldenHourMoment

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.spacingSM) {
            switch moment.phase {
            case .over:
                Text("Ended at \(moment.time(moment.golden.end))")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(Theme.foreground)
            case .before, .during:
                Text(moment.phase == .before ? "Starts in" : "Ends in")
                    .font(.subheadline)
                    .foregroundStyle(Theme.primary)
                CountdownText(moment: moment)
                    .font(.system(.title, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.foreground)
            }
            // The digits take all the width they are given.
            if let crossing = moment.golden.crossing {
                Text("\(moment.golden.isMorning ? "Sunrise" : "Sunset") \(Text(moment.time(crossing)).foregroundStyle(Theme.foreground))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.primary)
                    .fixedSize()
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LockScreenCountdown: View {
    let moment: GoldenHourMoment

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacingSM) {
            HStack(spacing: Theme.spacingSM) {
                Label(moment.golden.title, systemImage: moment.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.sunAccent)
                Spacer(minLength: Theme.spacingSM)
                Text(moment.placeName).privacySensitive().font(.caption).foregroundStyle(Theme.mutedForeground)
            }
            .lineLimit(1)
            CountdownLine(moment: moment)
            GoldenHourBar(moment: moment)
        }
    }
}

/// From the hour before to the end, with the golden hour itself as the brighter part. The bar moves by
/// itself, so it is right even when iOS does not draw the rest again.
private struct GoldenHourBar: View {
    let moment: GoldenHourMoment

    var body: some View {
        let start = moment.golden.start.timeIntervalSince(moment.appears) / moment.golden.end.timeIntervalSince(moment.appears)
        VStack(spacing: 6) {
            ProgressView(timerInterval: moment.appears...moment.golden.end, countsDown: false) {} currentValueLabel: {}
                .progressViewStyle(.linear)
                .tint(Theme.sunAccent)
                .overlay {
                    GeometryReader { geometry in
                        let x = geometry.size.width * start
                        // As high as the system's bar.
                        UnevenRoundedRectangle(bottomTrailingRadius: 2, topTrailingRadius: 2)
                            .fill(Theme.sunAccent.opacity(0.35))
                            .frame(width: geometry.size.width - x, height: 4)
                            .position(x: (geometry.size.width + x) / 2, y: geometry.size.height / 2)
                        Capsule()
                            .fill(Theme.foreground)
                            .frame(width: 2, height: 11)
                            .position(x: x, y: geometry.size.height / 2)
                    }
                }
                .accessibilityHidden(true)
            // Each time under its place on the bar. The start is never in the last third.
            time(moment.golden.end)
                .accessibilityLabel("Ends at \(moment.time(moment.golden.end))")
                .frame(maxWidth: .infinity, alignment: .trailing)
                .overlay {
                    GeometryReader { geometry in
                        time(moment.golden.start)
                            .accessibilityLabel("Starts at \(moment.time(moment.golden.start))")
                            .fixedSize()
                            .position(x: geometry.size.width * start, y: geometry.size.height / 2)
                    }
                }
        }
    }

    private func time(_ date: Date) -> some View {
        Text(moment.time(date))
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.primary)
            .lineLimit(1)
    }
}
