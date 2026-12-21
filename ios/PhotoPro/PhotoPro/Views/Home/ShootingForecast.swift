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
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.spacingMD))
        let choices = Self.windows(in: weather.dailyScores, pinnedDate: plan.isLive ? nil : date, zone: location.timeZone)
        if !choices.isEmpty {
            VStack(spacing: Theme.spacingSM) {
                ForecastWarning()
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
            let message = Self.emptyMessage(hasForecast: weather.forecast != nil, error: weather.error)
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
    static func emptyMessage(hasForecast: Bool, error: String?) -> (text: String, detail: String?) {
        guard !hasForecast, let error else {
            return ("No forecast for this date. Check Week for available hours.", error)
        }
        return (error, nil)
    }

    struct Choice: Identifiable {
        let dayID: String
        let window: PhotoWindow
        var id: WeatherProfile { window.profile }
    }

    /// The next sunset and night may belong to different evenings. A pinned day
    /// stays on that evening, including the hours after midnight of its night.
    static func windows(in days: [DailyPhotoScore], pinnedDate: Date?, zone: TimeZone) -> [Choice] {
        let eligible = days.filter { day in
            pinnedDate.map { AstroDateHelper.isSameDay(day.displayDate, $0, in: zone) } ?? true
        }
        return [WeatherProfile.sunset, .night].compactMap { profile in
            for day in eligible {
                if let window = day.windows.first(where: { $0.profile == profile }) {
                    return Choice(dayID: day.id, window: window)
                }
            }
            return nil
        }
    }
}

private struct ForecastTile: View {
    let window: PhotoWindow
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(PlanningStore.self) private var plan
    @Environment(\.compactPhone) private var compact

    var body: some View {
        let night = window.profile == .night
        let day = plan.isLive && AstroDateHelper.isSameDay(plan.now, window.bestTime, in: location.timeZone)
            ? "Today" : Formatting.formatDateShort(window.bestTime, timeZone: location.timeZone)
        let time = Formatting.formatForecastTime(window.bestTime, format: settings.timeFormat, timeZone: location.timeZone)
        VStack(alignment: .leading, spacing: compact ? 6 : 9) {
            Label(night ? "Night" : "Sunset", systemImage: night ? "moon.stars.fill" : "sunset.fill")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(night ? Theme.moonAccent : Theme.sunAccent)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.spacingXS) {
                    score.fixedSize()
                    Spacer(minLength: 0)
                    rating.fixedSize()
                }
                VStack(alignment: .leading, spacing: Theme.spacingXS) {
                    score
                    rating
                }
            }
            Text("\(day) at \(time)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(Theme.mutedForeground)
                .minimumScaleFactor(0.9)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, compact ? 5 : 7)
        .observatoryPanel()
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(night ? "Night" : "Sunset"), \(day) at \(time)")
        .accessibilityValue("\(window.score) out of 100, \(window.conditions.rating)")
    }

    private var score: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text("\(window.score)")
                .font(.system(.title2, design: .rounded, weight: .semibold))
            Text("/100").font(.caption).foregroundStyle(Theme.mutedForeground)
        }
    }

    private var rating: some View {
        Text(window.conditions.rating)
            .font(.subheadline)
            .foregroundStyle(Theme.primary)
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
                        Text(day.bestProfile == .night ? "Night" : "Sunset").font(.subheadline.bold())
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
