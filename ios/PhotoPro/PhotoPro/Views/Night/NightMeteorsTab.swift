import SwiftUI

struct NightMeteorsTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location

    var body: some View {
        let zone = location.timeZone
        let showers = MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: plan.eventsStart(in: zone), months: 12,
            userLatitude: location.latitude, timeZone: zone
        )

        if let next = showers.first {
            VStack(alignment: .leading, spacing: 0) {
                MeteorOverview(shower: next)
                upcoming("Next showers", showers: showers.dropFirst().prefix(2))
                MeteorPeakDetails(shower: next)
                upcoming("Later showers", showers: showers.dropFirst(3))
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
                    } label: {
                        ObservatoryRow(shower.name, value: Formatting.formatDateShort(shower.peakDate, timeZone: location.timeZone),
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
        let days = AstroDateHelper.dayDifference(from: reference, to: shower.peakDate, in: zone)
        let time = Formatting.formatTime(shower.peakDate, format: settings.timeFormat, timeZone: zone)
        let detail = switch days {
        case 0: "Peak at \(time)"
        case 1: "Peak in 1 day"
        case 2...: "Peak in \(days) days"
        default: "Peaked at \(time)"
        }
        let rating = MeteorCalculator.getZhrRating(shower.zhr)

        VStack(alignment: .leading, spacing: 0) {
            ObservatoryDial(
                title: shower.name, symbol: "sparkles",
                value: Formatting.formatDateShort(shower.peakDate, timeZone: zone), detail: detail,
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
            ObservatoryRow("Max radiant altitude", value: Formatting.formatDegrees(shower.maxRadiantAltitude), symbol: "location.north", accent: Theme.moonAccent)
                .accessibilityHint(shower.visibilityRating)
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
            Label("\(date) at \(time) \(abbreviation)", systemImage: "clock")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(Theme.moonAccent)
            if shower.isActive {
                Text(plan.isLive ? "Active now" : "Active on the selected date")
                    .foregroundStyle(Theme.scoreExcellent)
            }
            Text(shower.description)
                .foregroundStyle(Theme.primary)
            if SunCalculator.getSunPosition(date: shower.peakDate, lat: location.latitude, lon: location.longitude).altitude > -6 {
                Label("The peak falls in daylight or twilight here.", systemImage: "sun.horizon")
                    .foregroundStyle(Theme.sunAccent)
            }
            if let forecast = weather.forecast,
               let hour = WeatherScoring.nightNearPeak(forecast: forecast, shower: shower, now: plan.now, zone: zone) {
                Text("Night forecast for \(Formatting.formatDateTime(hour.time, format: settings.timeFormat, timeZone: zone))")
                    .foregroundStyle(Theme.mutedForeground)
                WeatherBadge(conditions: WeatherScoring.scoreWeatherConditions(profile: .night, weather: hour), showRating: true)
            }
        }
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
    }
}
