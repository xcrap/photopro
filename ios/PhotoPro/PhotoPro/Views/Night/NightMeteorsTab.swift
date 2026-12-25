import SwiftUI

struct NightMeteorsTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    private var stores = AppStores()

    var body: some View {
        let zone = location.timeZone
        let showers = MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: plan.eventsStart(in: zone), months: 12,
            userLatitude: location.latitude, longitude: location.longitude, timeZone: zone, includingRecentPeaks: true
        )

        if let index = MeteorCalculator.nextVisibleIndex(in: showers) ?? showers.indices.first {
            let next = showers[index]
            let later = showers.dropFirst(index + 1)
            VStack(alignment: .leading, spacing: 0) {
                MeteorOverview(shower: next)
                upcoming("Next showers", showers: later.prefix(2))
                MeteorPeakDetails(shower: next)
                upcoming("Earlier peaks without dark skies", showers: showers.prefix(index))
                upcoming("Later showers", showers: later.dropFirst(2))
            }
        } else {
            ContentUnavailableView("No upcoming meteor showers", systemImage: "sparkles")
        }
    }

    @ViewBuilder
    private func upcoming(_ title: String, showers: ArraySlice<MeteorShowerEvent>) -> some View {
        if !showers.isEmpty {
            ObservatoryHeading(title)
            VStack(spacing: 0) {
                ForEach(showers) { shower in
                    NavigationLink {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                MeteorOverview(shower: shower)
                                MeteorPeakDetails(shower: shower)
                            }
                            .padding(Theme.pageInset)
                            .frame(maxWidth: 720)
                        }
                        .background(Theme.background)
                        .navigationTitle(shower.name)
                        .navigationSubtitle(location.displayName)
                        .toolbarTitleDisplayMode(.inline)
                        .environment(stores)
                    } label: {
                        ObservatoryRow(shower.name, value: MeteorCalculator.nightLabel(for: shower, longitude: location.longitude, timeZone: location.timeZone),
                                       symbol: "sparkles", accent: Theme.moonAccent, compact: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Show peak time and viewing conditions")
                }
            }
            .observatoryPanel()
        }
    }
}

private struct MeteorOverview: View {
    let shower: MeteorShowerEvent
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let zone = location.timeZone
        let reference = plan.eventsStart(in: zone)
        let detail = peakDetail(from: reference, in: zone)
        let rating = MeteorCalculator.getZhrRating(shower.zhr)

        VStack(alignment: .leading, spacing: 0) {
            ObservatoryDial(
                title: shower.name, symbol: "sparkles",
                value: MeteorCalculator.nightLabel(for: shower, longitude: location.longitude, timeZone: zone), detail: detail,
                progress: progress(at: reference), accent: Theme.moonAccent
            )
            .accessibilityHint("The arc follows the shower from the start of activity to its peak.")

            ObservatoryHeading("Viewing conditions")
            ObservatoryRow("Peak rate", value: "\(shower.zhr) per hour", symbol: "sparkles", accent: Theme.moonAccent)
                .accessibilityLabel("Up to \(shower.zhr) meteors per hour")
                .accessibilityValue("\(rating) of 3 stars")
            ObservatoryDivider()
            ObservatoryRow("Moonlight", value: "\(Int(shower.moonIllumination.rounded()))%", symbol: "moon", accent: Theme.moonAccent)
                .accessibilityLabel("Moon illumination at peak, \(Int(shower.moonIllumination.rounded())) percent")
            ObservatoryDivider()
            ObservatoryRow("Max radiant altitude", value: shower.maxRadiantAltitude.map(Formatting.formatDegrees) ?? "No dark sky", symbol: "location.north",
                           accent: Theme.moonAccent, note: shower.visibilityRating)
        }
    }

    /// Under 24 hours ahead in live mode, a countdown with the local peak time. Otherwise whole
    /// calendar days in the location time zone.
    private func peakDetail(from reference: Date, in zone: TimeZone) -> String {
        let time = Formatting.formatTime(shower.peakDate, format: settings.timeFormat, timeZone: zone)
        let interval = shower.peakDate.timeIntervalSince(reference)
        if interval < 0 { return "Peaked at \(time)" }
        if plan.isLive && interval < 24 * 3600 {
            return "Peak in \(Formatting.formatCountdown(seconds: max(1, Int(interval)))), at \(time)"
        }
        let days = AstroDateHelper.dayDifference(from: reference, to: shower.peakDate, in: zone)
        switch days {
        case 0: return "Peak at \(time)"
        case 1: return plan.isLive ? "Peak tomorrow at \(time)" : "Peak in 1 day"
        default: return "Peak in \(days) days"
        }
    }

    /// The arc starts when the shower becomes active. Its endpoint is the actual peak instant.
    private func progress(at reference: Date) -> Double {
        let rise = shower.peakDate.timeIntervalSince(shower.startDate)
        guard rise > 0 else { return 0 }
        return min(1, max(0, reference.timeIntervalSince(shower.startDate) / rise))
    }
}

private struct MeteorPeakDetails: View {
    let shower: MeteorShowerEvent
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let zone = location.timeZone
        let date = Formatting.formatDate(shower.peakDate, timeZone: zone)
        let time = Formatting.formatTime(shower.peakDate, format: settings.timeFormat, timeZone: zone)
        let abbreviation = Formatting.timeZoneAbbreviation(zone, at: shower.peakDate)

        ObservatoryHeading("\(shower.name) peak")
        VStack(alignment: .leading, spacing: Theme.spacingSM) {
            if shower.maxRadiantAltitude != nil {
                Label("Night of \(MeteorCalculator.nightLabel(for: shower, longitude: location.longitude, timeZone: zone))",
                      systemImage: "moon.stars")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.moonAccent)
            }
            Label("\(date) at \(time) \(abbreviation)", systemImage: "clock")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(Theme.moonAccent)
            if shower.isActive {
                Text(plan.isLive ? "Active now" : "Active on the selected date")
                    .foregroundStyle(Theme.scoreExcellent)
            }
            Text(shower.description)
                .foregroundStyle(Theme.primary)
            if shower.maxRadiantAltitude == nil {
                Label("The sky does not get dark here at the peak, so expect to see no meteors.", systemImage: "sun.horizon")
                    .foregroundStyle(Theme.sunAccent)
            } else if SunCalculator.getSunPosition(date: shower.peakDate, lat: location.latitude, lon: location.longitude).altitude > -6 {
                Label("The peak falls in daylight or twilight here.", systemImage: "sun.horizon")
                    .foregroundStyle(Theme.sunAccent)
            }
            if shower.maxRadiantAltitude != nil, let forecast = weather.forecast,
               let hour = WeatherScoring.nightNearPeak(forecast: forecast, shower: shower, now: plan.now, zone: zone) {
                Text("Night forecast for \(Formatting.formatDateTime(hour.time, format: settings.timeFormat, timeZone: zone))")
                    .foregroundStyle(Theme.mutedForeground)
                EventWeatherBadge(conditions: WeatherScoring.scoreWeatherConditions(profile: .night, weather: hour, rules: weather.rules))
            }
        }
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
    }
}
