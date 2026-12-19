import SwiftUI

struct NightMeteorsTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let showers = MeteorCalculator.getUpcomingMeteorShowers(
            fromDate: plan.eventsStart(in: location.timeZone), months: 12,
            userLatitude: location.latitude, timeZone: location.timeZone
        )
        LazyVStack(alignment: .leading, spacing: Theme.spacingLG) {
            if showers.isEmpty {
                ContentUnavailableView("No upcoming meteor showers", systemImage: "sparkles")
            }
            ForEach(showers) { shower in
                VStack(alignment: .leading, spacing: Theme.spacingMD) {
                    let date = Formatting.formatDate(shower.peakDate, timeZone: location.timeZone)
                    let time = Formatting.formatTime(shower.peakDate, format: settings.timeFormat, timeZone: location.timeZone)
                    Text("Peak on \(date) at \(time)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                    Text(shower.name).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    if shower.isActive {
                        Text(plan.isLive ? "Active now" : "Active on the selected date").foregroundStyle(Theme.scoreExcellent)
                    }
                    VStack(alignment: .leading, spacing: Theme.spacingSM) {
                        let rating = MeteorCalculator.getZhrRating(shower.zhr)
                        Label("Up to \(shower.zhr) meteors per hour", systemImage: "sparkles")
                            .accessibilityValue("\(rating) of 3 stars")
                        Label("\(Int(shower.moonIllumination.rounded()))% moon illumination", systemImage: "moon.fill")
                        Label(shower.visibilityRating, systemImage: "eye")
                    }
                    .foregroundStyle(Theme.primary)
                    Text(shower.description).foregroundStyle(Theme.mutedForeground)
                    if SunCalculator.getSunPosition(date: shower.peakDate, lat: location.latitude, lon: location.longitude).altitude > -6 {
                        Label("The peak falls in daylight or twilight here.", systemImage: "sun.horizon")
                            .foregroundStyle(Theme.scoreFair)
                    }
                    if let forecast = weather.forecast,
                       let hour = WeatherScoring.nightNearPeak(forecast: forecast, shower: shower, now: plan.now, zone: location.timeZone) {
                        Divider()
                        Text("Night forecast for \(Formatting.formatDateTime(hour.time, format: settings.timeFormat, timeZone: location.timeZone))")
                        WeatherBadge(conditions: WeatherScoring.scoreWeatherConditions(profile: .night, weather: hour), showRating: true)
                    }
                }
                .font(.subheadline)
                .surfaceCard(accent: Theme.moonAccent)
            }
        }
    }
}
