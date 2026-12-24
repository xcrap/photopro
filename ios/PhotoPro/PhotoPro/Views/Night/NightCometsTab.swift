import SwiftUI

struct NightCometsTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let zone = location.timeZone
        let comets = CometCalculator.getComets(userLatitude: location.latitude, now: plan.eventsStart(in: zone))
        LazyVStack(alignment: .leading, spacing: Theme.spacingXL) {
            if comets.isEmpty {
                ContentUnavailableView {
                    Label("No comets listed for this location and date", systemImage: "wind")
                } description: {
                    if let last = CometCalculator.lastCoveredDate {
                        Text("Bundled comet data covers through \(Formatting.formatDate(last, timeZone: zone)).")
                    }
                }
            }
            if !comets.isEmpty {
                Text("Brightness and peak dates are estimates. Comets can brighten or fade unexpectedly.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
            }
            ForEach(comets) { comet in
                VStack(alignment: .leading, spacing: 0) {
                    Label("Estimated peak on \(Formatting.formatDate(comet.peakDate, timeZone: zone))", systemImage: "calendar")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.moonAccent)
                    Text(comet.name)
                        .font(.title2.weight(.semibold))
                        .padding(.top, Theme.spacingSM)
                        .accessibilityAddTraits(.isHeader)
                    if comet.isActive {
                        Text(plan.isLive ? "Active now" : "Active on the selected date")
                            .font(.subheadline)
                            .foregroundStyle(Theme.scoreExcellent)
                            .padding(.top, Theme.spacingXS)
                    }

                    ObservatoryHeading("Viewing conditions")
                    VStack(spacing: 0) {
                        ObservatoryRow("Est. magnitude", value: String(format: "%.1f", comet.peakMagnitude),
                                       symbol: "eye", accent: Theme.moonAccent, note: comet.magnitudeRating)
                        if let time = comet.viewingTime {
                            ObservatoryDivider()
                            ObservatoryRow("Best time", value: time, symbol: "clock", accent: Theme.moonAccent)
                        }
                        if let direction = comet.viewingDirection {
                            ObservatoryDivider()
                            ObservatoryRow("Look towards", value: direction, symbol: "location.north", accent: Theme.moonAccent)
                        }
                    }
                    .observatoryPanel()

                    Text(comet.description)
                        .font(.subheadline)
                        .foregroundStyle(Theme.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Theme.spacingLG)
                    if let forecast = weather.forecast,
                       let hour = WeatherScoring.nightNearPeak(forecast: forecast, comet: comet, now: plan.now, zone: zone) {
                        Text("Night forecast for \(Formatting.formatDateTime(hour.time, format: settings.timeFormat, timeZone: zone))")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                            .padding(.top, Theme.spacingSM)
                        EventWeatherBadge(conditions: WeatherScoring.scoreWeatherConditions(profile: .night, weather: hour, rules: weather.rules))
                    }
                }
            }
        }
    }
}
