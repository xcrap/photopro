import SwiftUI

struct ShootingForecast: View {
    let date: Date
    @Environment(WeatherStore.self) private var weather
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    private var zone: TimeZone { location.timeZone }

    private var selectedDay: DailyPhotoScore? {
        // After midnight the remaining hours of last night's window come first.
        weather.dailyScores.first { day in
            AstroDateHelper.isSameDay(day.displayDate, date, in: zone) ||
            (plan.isLive && AstroDateHelper.isSameDay(day.bestTime, date, in: zone))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacingSM) {
            if let day = selectedDay {
                let score = day.conditions
                let color = Theme.scoreColor(for: score.score)
                let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    Text(title(for: day))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.scoreGood)
                    if typeSize < .xxLarge { Spacer(minLength: 0) }
                    WeatherBadge(conditions: score, showRating: true)
                }
                NavigationLink(value: ShotMap(time: day.bestTime, body: day.bestProfile == .night ? .moon : .sun)) {
                    VStack(alignment: .leading, spacing: Theme.spacingXS) {
                        Text(day.bestProfile == .night ? "Night photography" : "Sunset photography")
                            .font(.title3.bold())
                        HStack(alignment: .firstTextBaseline) {
                            Text("Best at \(Formatting.formatTime(day.bestTime, format: settings.timeFormat, timeZone: zone)) on \(Formatting.formatDateShort(day.bestTime, timeZone: zone))")
                                .font(.body.monospacedDigit())
                            Spacer(minLength: 0)
                            Image(systemName: "map").foregroundStyle(Theme.scoreGood)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Show the best hour on the map")
                Divider().padding(.vertical, Theme.spacingXS)
                Text(score.summary).font(.subheadline).foregroundStyle(color)
                Text("\(score.cloudCover)% cloud cover, \(Int(score.windSpeed.rounded())) km/h wind")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                if weather.isStale { Label("Saved forecast", systemImage: "clock").foregroundStyle(Theme.scoreFair) }
            } else if weather.isLoading {
                ProgressView("Checking conditions")
            } else {
                Label("Shooting conditions", systemImage: "cloud.sun").font(.headline)
                Text(weather.error ?? (plan.isLive ? "No forecast for tonight." : "No forecast for this date. Check Week for available nights."))
                    .foregroundStyle(Theme.mutedForeground)
                    .font(.subheadline)
            }
        }
        .surfaceCard(accent: Theme.scoreGood)
    }

    private func title(for day: DailyPhotoScore) -> String {
        if !plan.isLive { return "Selected evening" }
        return AstroDateHelper.isSameDay(day.displayDate, date, in: zone) ? "Tonight" : "Before dawn"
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
            if weather.isStale { Label("Saved forecast", systemImage: "clock").foregroundStyle(Theme.scoreFair) }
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
