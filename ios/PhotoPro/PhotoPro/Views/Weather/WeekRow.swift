import SwiftUI

struct WeekRow: View {
    let row: WeekComparison.Row
    let profile: WeatherProfile
    let accent: Color
    let isBest: Bool

    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(\.compactPhone) private var compact
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var dayWidth: CGFloat = 74
    @ScaledMetric(relativeTo: .footnote) private var timeWidth: CGFloat = 42
    @ScaledMetric(relativeTo: .callout) private var scoreWidth: CGFloat = 30

    private var zone: TimeZone { location.timeZone }

    var body: some View {
        let date = row.day.displayDate
        let today = AstroDateHelper.isSameDay(date, plan.now, in: zone)
        let label = Formatting.string(from: date, pattern: today ? "'Today' d" : "EEE d", timeZone: zone)
        let day = Text(label)
            .foregroundStyle(Theme.foreground)
            .font(.subheadline.weight(isBest ? .semibold : .regular))

        Group {
            if let window = row.window {
                let time = Formatting.formatForecastTime(window.bestTime, format: settings.timeFormat, timeZone: zone)
                let repeated = Formatting.repeatedTimeOffset(at: window.bestTime, in: zone) != nil
                let overnight = !AstroDateHelper.isSameDay(date, window.bestTime, in: zone)
                let dateTime = Formatting.formatDateTime(window.bestTime, format: settings.timeFormat, timeZone: zone)
                let value = Text("\(window.score)")
                    .font(.system(.callout, design: .rounded, weight: .semibold))
                    .foregroundStyle(isBest ? accent : Theme.primary)
                Group {
                    if typeSize >= .xxLarge {
                        VStack(alignment: .leading, spacing: Theme.spacingXS) {
                            day
                            Text(overnight ? dateTime : time)
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(Theme.mutedForeground)
                            HStack(spacing: Theme.spacingMD) {
                                scoreBar(window.score)
                                value
                            }
                        }
                        .padding(.vertical, Theme.spacingSM)
                    } else {
                        HStack(spacing: Theme.spacingMD) {
                            day.frame(width: dayWidth, alignment: .leading)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(time).font(.system(.footnote, design: .rounded).monospacedDigit())
                                if overnight {
                                    Text(Formatting.formatDateShort(window.bestTime, timeZone: zone))
                                        .font(.caption2)
                                }
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .foregroundStyle(Theme.mutedForeground)
                            // Only a repeated clock needs extra room. Let the bar yield that space.
                            .frame(width: repeated ? nil : (settings.timeFormat == .twelveHour ? timeWidth * 1.65 : timeWidth),
                                   alignment: .leading)
                            .layoutPriority(repeated ? 1 : 0)

                            scoreBar(window.score)
                            value.frame(width: scoreWidth, alignment: .trailing)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(window.profile.rawValue.capitalized), \(dateTime)")
                .accessibilityValue("\(window.score) out of 100, \(window.conditions.rating)\(isBest ? ", best of the week" : "")")
            } else {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingXS))
                    : AnyLayout(HStackLayout(spacing: Theme.spacingMD))
                layout {
                    day
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Text(missing)
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedForeground)
                }
                .padding(.vertical, Theme.spacingXS)
                .accessibilityElement(children: .combine)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: compact ? 44 : 49, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// Why the day has no score here: its sunrise or sunset is behind us, or there is none to score.
    private var missing: String {
        let sun = SunCalculator.getSunTimes(date: row.day.displayDate, lat: location.latitude, lon: location.longitude, timeZone: zone)
        let time = profile == .sunrise ? sun.sunrise : profile == .sunset ? sun.sunset : nil
        return time.map { $0 < plan.now } == true ? "Already over" : "No \(profile.rawValue) score"
    }

    private func scoreBar(_ score: Int) -> some View {
        GeometryReader { geometry in
            Capsule().fill(Color.white.opacity(0.09))
            Capsule()
                .fill(isBest ? accent : accent.opacity(0.45))
                .frame(width: geometry.size.width * Double(score) / 100)
        }
        .frame(height: 5)
    }
}
