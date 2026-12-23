import SwiftUI

struct DayScoreCard: View {
    let day: DailyPhotoScore
    let initialProfile: WeatherProfile

    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedProfile: WeatherProfile?

    private var zone: TimeZone { location.timeZone }
    private var window: PhotoWindow {
        day.windows.first { $0.profile == (selectedProfile ?? initialProfile) } ?? day.best
    }

    var body: some View {
        let selected = window
        let conditions = selected.conditions
        VStack(alignment: .leading, spacing: Theme.spacingMD) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    dateHeading.fixedSize()
                    Spacer(minLength: Theme.spacingSM)
                    WeatherBadge(conditions: conditions, showRating: true).fixedSize()
                }
                VStack(alignment: .leading, spacing: Theme.spacingXS) {
                    dateHeading
                    WeatherBadge(conditions: conditions, showRating: true)
                }
            }

            if day.windows.count == 1 {
                timeLabel(selected)
            } else {
                let layout = typeSize >= .xxLarge
                    ? AnyLayout(VStackLayout(spacing: Theme.spacingSM))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.spacingSM))
                layout {
                    ForEach(day.windows) { option in
                        windowButton(option, selected: option.profile == selected.profile)
                    }
                }
            }

            VStack(alignment: .leading, spacing: Theme.spacingXS) {
                Text(conditions.summary)
                    .font(.subheadline)
                    .foregroundStyle(Theme.foreground)
                trendLabel(selected)
            }
            .fixedSize(horizontal: false, vertical: true)

            metrics(conditions)

            NavigationLink(value: ShotMap(time: selected.bestTime, body: selected.profile.isSunEvent ? .sun : .moon)) {
                Label("Plan on map", systemImage: "map")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Theme.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.radiusMD))
            }
            .accessibilityLabel("Plan \(selected.profile.rawValue) on map, \(timeText(selected))")
        }
        .surfaceCard(accent: Theme.scoreColor(for: selected.score))
    }

    private var dateHeading: some View {
        let offset = AstroDateHelper.dayDifference(from: plan.now, to: day.displayDate, in: zone)
        let shortDate = Formatting.formatDateShort(day.displayDate, timeZone: zone)
        let label = switch offset {
        case -1: "Early this morning"
        case 0: "Today, \(shortDate)"
        case 1: "Tomorrow, \(shortDate)"
        default: Formatting.formatWeekdayDate(day.displayDate, timeZone: zone)
        }
        return Text(label)
            .font(Theme.headlineFont)
            .foregroundStyle(Theme.foreground)
            .accessibilityAddTraits(.isHeader)
    }

    /// Keep the night with its evening, but show the actual date of a shoot after midnight.
    private func timeText(_ option: PhotoWindow) -> String {
        if AstroDateHelper.isSameDay(day.displayDate, option.bestTime, in: zone) {
            return Formatting.formatForecastTime(option.bestTime, format: settings.timeFormat, timeZone: zone)
        }
        return Formatting.formatDateTime(option.bestTime, format: settings.timeFormat, timeZone: zone)
    }

    private func timeLabel(_ option: PhotoWindow) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacingXS) {
            HStack(spacing: Theme.spacingXS) {
                Image(systemName: option.profile.symbol)
                Text(option.profile.label)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.accent(for: option.profile))
            if day.windows.count > 1 {
                HStack(spacing: Theme.spacingXS) {
                    Text("\(option.score)").font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
                    if day.bestProfile == option.profile {
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(Theme.sunAccent)
                            .accessibilityLabel("Best of the day")
                    }
                }
            }
            Text(timeText(option))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .multilineTextAlignment(.leading)
        }
        .foregroundStyle(Theme.foreground)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func windowButton(_ option: PhotoWindow, selected: Bool) -> some View {
        let accent = Theme.accent(for: option.profile)
        let shape = RoundedRectangle(cornerRadius: Theme.radiusMD)
        return Button {
            selectedProfile = option.profile
        } label: {
            timeLabel(option)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(Theme.spacingSM)
                .background(selected ? accent.opacity(0.12) : Theme.foreground.opacity(0.035), in: shape)
                .overlay(shape.strokeBorder(selected ? accent : Theme.border, lineWidth: selected ? 2 : 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(option.profile.label), \(timeText(option))")
        .accessibilityValue("\(option.score) out of 100, \(option.conditions.rating)\(option.profile == day.bestProfile ? ", best of the day" : "")")
        .accessibilityHint("Shows these conditions and updates the map link")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func trendLabel(_ option: PhotoWindow) -> some View {
        if let trend = option.trend, let delta = option.trendDelta {
            let change = delta > 0 ? "+\(delta)" : "\(delta)"
            let next = switch option.profile {
            case .sunrise: "the next morning"
            case .sunset: "the next evening"
            default: "the next night"
            }
            let points = abs(delta) == 1 ? "1 point" : "\(abs(delta)) points"
            let spokenChange = delta == 0 ? "no change" : "\(points) \(delta > 0 ? "higher" : "lower")"
            Text("\(trend.label) \(next) (\(change))")
                .font(.caption)
                .accessibilityLabel("\(trend.spokenLabel) \(next), \(spokenChange)")
                .foregroundStyle(trend == .improving ? Theme.scoreExcellent : trend == .declining ? Theme.scoreFair : Theme.mutedForeground)
        }
    }

    private func metrics(_ conditions: ScoredConditions) -> some View {
        let column = GridItem(.flexible(), spacing: Theme.spacingSM)
        return LazyVGrid(columns: Array(repeating: column, count: typeSize >= .xxLarge ? 1 : 3), spacing: Theme.spacingMD) {
            metric("Wind", icon: "wind", value: "\(Int(conditions.windSpeed.rounded())) km/h")
            metric("Clouds", icon: "cloud", value: "\(conditions.cloudCover)%")
            metric("Humidity", icon: "humidity", value: "\(conditions.humidity)%")
            if let gusts = conditions.windGusts {
                metric("Gusts", icon: "wind", value: "\(Int(gusts.rounded())) km/h")
            }
            if let precipitation = conditions.precipitation {
                metric("Rain/snow", icon: "cloud.rain", value: String(format: "%.1f mm", precipitation))
                    .accessibilityLabel("Rain or snow, \(String(format: "%.1f", precipitation)) millimeters")
            }
        }
    }

    private func metric(_ label: String, icon: String, value: String) -> some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(HStackLayout(spacing: Theme.spacingSM))
            : AnyLayout(VStackLayout(spacing: Theme.spacingXS))
        return layout {
            Label(label, systemImage: icon)
                .font(.caption)
                .foregroundStyle(Theme.mutedForeground)
            Text(value)
                .font(.subheadline.weight(.medium).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: typeSize >= .xxLarge ? .leading : .center)
        .accessibilityElement(children: .combine)
    }
}
