import SwiftUI

struct ShootingForecast: View {
    let date: Date
    @Environment(WeatherStore.self) private var weather
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: Theme.spacingMD))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.spacingSM))
        let choices = Self.windows(in: weather.dailyScores, pinnedDate: plan.isLive ? nil : date, zone: location.timeZone)
        if !choices.isEmpty {
            VStack(spacing: Theme.spacingSM) {
                ForecastWarning()
                Verdict(choices: choices)
                layout {
                    ForEach(choices) { option in
                        NavigationLink(value: WeekDetail(coordinateKey: location.coordinateKey, dayID: option.dayID, profile: option.id)) {
                            ForecastTile(window: option.window)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows conditions and map planning")
                        .accessibilityIdentifier("homeForecast.\(option.id.rawValue)")
                    }
                }
                // A full touch target that takes its extra height from the gaps around it.
                ForecastCredit()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, -Theme.spacingSM)
                    .padding(.bottom, -Theme.spacingMD)
            }
        } else if weather.isLoading || weather.forecast == nil && weather.error == nil {
            ProgressView("Checking conditions").frame(maxWidth: .infinity, minHeight: 88)
        } else {
            let end = weather.forecast?.hourly.time.last ?? 0
            let message = Self.emptyMessage(
                hasForecast: weather.forecast != nil, hasScores: !weather.dailyScores.isEmpty,
                hasEnded: end < Date().timeIntervalSince1970, error: weather.error
            )
            VStack(alignment: .leading, spacing: Theme.spacingSM) {
                Label("Shooting conditions", systemImage: "cloud.sun").font(.headline)
                Text(message.text)
                    .foregroundStyle(Theme.mutedForeground)
                    .font(.subheadline)
                if let detail = message.detail {
                    Text(detail)
                        .foregroundStyle(Theme.scoreFair)
                        .font(.footnote)
                }
                if weather.error != nil {
                    Button { Task { await weather.refresh(at: location) } } label: {
                        Text("Try again").frame(minHeight: 44).contentShape(Rectangle())
                    }
                }
            }
            .surfaceCard()
        }
    }

    /// With a saved forecast, the missing date is the news and a failed refresh comes second.
    static func emptyMessage(hasForecast: Bool, hasScores: Bool = true, hasEnded: Bool = false, error: String?) -> (text: String, detail: String?) {
        if hasForecast, hasEnded { return ("The saved forecast has run out. Connect to the internet for a new one.", nil) }
        guard !hasForecast, let error else {
            return (hasScores ? "No forecast for this date. Check Week for available hours."
                        : "This forecast has no sunrise, sunset or night hours here.", error)
        }
        return (error, nil)
    }

    struct Choice: Identifiable {
        let day: DailyPhotoScore
        let window: PhotoWindow
        var dayID: String { day.id }
        var id: WeatherProfile { window.profile }
    }

    /// The next sunrise, sunset and night, in the order they come. They may belong to different days.
    /// A pinned day keeps to its own, including the hours after midnight of its night.
    static func windows(in days: [DailyPhotoScore], pinnedDate: Date?, zone: TimeZone) -> [Choice] {
        let eligible = days.filter { day in
            pinnedDate.map { AstroDateHelper.isSameDay(day.displayDate, $0, in: zone) } ?? true
        }
        return [WeatherProfile.sunrise, .sunset, .night].compactMap { profile in
            for day in eligible {
                if let window = day.windows.first(where: { $0.profile == profile }) {
                    return Choice(day: day, window: window)
                }
            }
            return nil
        }
        .sorted { $0.window.bestTime < $1.window.bestTime }
    }
}

private struct ForecastTile: View {
    let window: PhotoWindow
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(PlanningStore.self) private var plan
    @Environment(\.compactPhone) private var compact
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let label = window.profile.label
        let day = plan.isLive
            ? Formatting.formatRelativeDay(window.bestTime, from: plan.now, timeZone: location.timeZone)
            : Formatting.formatDateShort(window.bestTime, timeZone: location.timeZone)
        let time = Formatting.formatForecastTime(window.bestTime, format: settings.timeFormat, timeZone: location.timeZone)
        let title = Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent(for: window.profile))
        Group {
            if typeSize >= .xxLarge {
                HStack(spacing: Theme.spacingLG) {
                    ScoreRing(score: window.score)
                    VStack(alignment: .leading, spacing: Theme.spacingXS) {
                        title
                        Text("\(day) at \(time)").font(.footnote.monospacedDigit()).foregroundStyle(Theme.primary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: compact ? 5 : Theme.spacingSM) {
                    ScoreRing(score: window.score, size: compact ? 44 : 52)
                    VStack(spacing: 1) {
                        title
                        Text(time).foregroundStyle(Theme.primary)
                        Text(day).foregroundStyle(Theme.mutedForeground)
                    }
                    .font(.footnote.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, compact ? 6 : 10)
        .observatoryPanel(inset: Theme.spacingSM)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(day) at \(time)")
        .accessibilityValue("\(window.score) out of 100, \(window.conditions.rating)")
    }
}

struct BestDays: View {
    @Environment(WeatherStore.self) private var weather
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: Theme.spacingMD) {
            Text("Best of the week").font(.headline).accessibilityAddTraits(.isHeader)
            ForecastWarning()
            ForEach(weather.getTopDays(count: 3)) { day in
                layout {
                    VStack(alignment: .leading, spacing: Theme.spacingXS) {
                        Text(day.bestProfile.label).font(.subheadline.bold())
                        Text(Formatting.formatDateTime(day.bestTime, format: settings.timeFormat, timeZone: location.timeZone))
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.primary)
                    }
                    if typeSize < .xxLarge { Spacer(minLength: 0) }
                    WeatherBadge(conditions: day.conditions, showRating: true)
                }
            }
        }
        .surfaceCard(accent: Theme.scoreGood)
    }
}
