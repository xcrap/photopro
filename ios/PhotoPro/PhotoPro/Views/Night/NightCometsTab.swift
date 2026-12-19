import SwiftUI

struct NightCometsTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather

    var body: some View {
        let comets = CometCalculator.getComets(userLatitude: location.latitude, now: plan.eventsStart(in: location.timeZone))
        LazyVStack(alignment: .leading, spacing: Theme.spacingLG) {
            if comets.isEmpty {
                ContentUnavailableView("No comets listed for this location and date", systemImage: "wind")
            }
            ForEach(comets) { comet in
                VStack(alignment: .leading, spacing: Theme.spacingMD) {
                    Text("Peak on \(Formatting.formatDate(comet.peakDate, timeZone: location.timeZone))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.cometAccent)
                    Text(comet.name).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    if comet.isActive {
                        Text(plan.isLive ? "Active now" : "Active on the selected date").foregroundStyle(Theme.scoreExcellent)
                    }
                    VStack(alignment: .leading, spacing: Theme.spacingSM) {
                        Label("Magnitude \(String(format: "%.1f", comet.peakMagnitude)), \(comet.magnitudeRating.lowercased())", systemImage: "eye")
                        if let time = comet.viewingTime { Label(time, systemImage: "clock") }
                        if let direction = comet.viewingDirection { Label("Look \(direction)", systemImage: "safari") }
                    }
                    .foregroundStyle(Theme.primary)
                    Text(comet.description).foregroundStyle(Theme.mutedForeground)
                    if let score = weather.getScoreForTime(comet.peakDate, profile: .night) {
                        WeatherBadge(conditions: score, showRating: true)
                    }
                }
                .font(.subheadline)
                .surfaceCard(accent: Theme.cometAccent)
            }
        }
    }
}
