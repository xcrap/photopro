import SwiftUI

struct NightCometsTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather

    var body: some View {
        let zone = location.timeZone
        let comets = CometCalculator.getComets(userLatitude: location.latitude, now: plan.eventsStart(in: zone))
        LazyVStack(alignment: .leading, spacing: Theme.spacingXL) {
            if comets.isEmpty {
                ContentUnavailableView("No comets listed for this location and date", systemImage: "wind")
            }
            ForEach(comets) { comet in
                VStack(alignment: .leading, spacing: 0) {
                    Label("Peak on \(Formatting.formatDate(comet.peakDate, timeZone: zone))", systemImage: "calendar")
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
                        ObservatoryRow("Magnitude", value: String(format: "%.1f", comet.peakMagnitude),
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
                    if let score = weather.getScoreForTime(comet.peakDate, profile: .night) {
                        WeatherBadge(conditions: score, showRating: true)
                            .padding(.top, Theme.spacingSM)
                    }
                }
            }
        }
    }
}
