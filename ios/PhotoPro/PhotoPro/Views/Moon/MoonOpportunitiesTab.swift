import SwiftUI

struct MoonOpportunitiesTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather
    @Environment(OpportunityStore.self) private var opportunities
    @State private var goodWeatherOnly = false

    var body: some View {
        let query = OpportunityQuery(location: location, plan: plan)
        if let events = opportunities.upcoming(for: query, from: plan.eventsStart(in: query.zone), live: plan.isLive) {
            let scored = events.map { RankedOpportunity(event: $0, weather: weather) }
            let covered = scored.count { $0.conditions != nil }
            let filtered = goodWeatherOnly ? scored.filter { ($0.conditions?.score ?? 0) >= 70 } : scored
            LazyVStack(alignment: .leading, spacing: Theme.spacingLG) {
                VStack(alignment: .leading, spacing: Theme.spacingSM) {
                    Toggle("Good weather only", isOn: $goodWeatherOnly)
                        .tint(Theme.proximityAccent)
                    Text("Forecasts for \(covered) of \(events.count) alignments in the next 365 days. Good weather starts at 70/100.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                    ForecastWarning()
                }
                if filtered.isEmpty {
                    if goodWeatherOnly && !events.isEmpty {
                        Text(covered == 0 ? "No forecasts cover these dates yet." : "No available forecast scores 70 or higher.")
                        Button { goodWeatherOnly = false } label: {
                            Text("Show all alignments").frame(minHeight: 44)
                        }
                    } else {
                        Text("No alignments in the next 365 days for this location.")
                    }
                }
                ForEach(filtered) { item in
                    OpportunityCard(item: item)
                }
            }
        } else {
            ProgressView("Finding alignments")
        }
    }
}

struct RankedOpportunity: Identifiable {
    let event: ProximityEvent
    let conditions: ScoredConditions?
    var id: String { event.id }

    @MainActor
    init(event: ProximityEvent, weather: WeatherStore) {
        self.event = event
        conditions = weather.getScoreForTime(event.sunTime, profile: .sunset, moonIllumination: event.moonIllumination)
    }
}

struct OpportunityCard: View {
    let item: RankedOpportunity
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let event = item.event
        let azimuth = PlannerRays.moonPosition(at: event.moonTime, lat: location.latitude, lon: location.longitude).azimuth
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingSM))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.spacingLG))
        VStack(alignment: .leading, spacing: Theme.spacingMD) {
            Text(Formatting.string(from: event.date, pattern: "EEE, MMM d, yyyy", timeZone: location.timeZone))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.proximityAccent)
            Text(event.timingDescription)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            layout {
                timeBox(event.type.moonLabel, event.moonTime, Theme.moonAccent, cardDay: event.date)
                timeBox(event.type.sunLabel, event.sunTime, Theme.sunAccent, cardDay: event.date)
            }
            VStack(alignment: .leading, spacing: Theme.spacingXS) {
                Label("Moon at \(Formatting.formatAzimuth(azimuth, decimals: 1)), \(Int(event.moonIllumination.rounded()))% lit", systemImage: "safari")
                Label("\(event.quality.label) alignment, \(event.alignmentDescription)", systemImage: "scope")
            }
            .font(.subheadline)
            .foregroundStyle(Theme.primary)
            Divider()
            VStack(alignment: .leading, spacing: Theme.spacingXS) {
                Text("Astronomy \(event.astronomyScore)/100")
                if let conditions = item.conditions, let combined = event.combinedScore(weather: conditions.score) {
                    layout {
                        Text("Weather")
                        WeatherBadge(conditions: conditions, showRating: true)
                    }
                    Text("Combined \(combined)/100").font(.headline)
                    ForecastWarning()
                } else {
                    Text("Forecast pending").foregroundStyle(Theme.mutedForeground)
                }
            }
            .font(.subheadline)
            NavigationLink(value: ShotMap(time: event.moonTime, body: .moon)) {
                Label("Plan on map", systemImage: "map")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.proximityAccent)
            .foregroundStyle(Theme.background)
            .accessibilityIdentifier("opportunityMap")
        }
        .surfaceCard(accent: Theme.proximityAccent)
    }

    /// A pair can straddle local midnight. The card is dated by its earlier event, so the later
    /// one names its own day, which is also the day the map opens on for a moon event.
    private func timeBox(_ title: String, _ date: Date, _ color: Color, cardDay: Date) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacingXS) {
            Text(title).font(.subheadline).foregroundStyle(color)
            Text(Formatting.formatTime(date, format: settings.timeFormat, timeZone: location.timeZone))
                .font(.title3.weight(.semibold).monospacedDigit())
            if !AstroDateHelper.isSameDay(date, cardDay, in: location.timeZone) {
                Text(Formatting.string(from: date, pattern: "EEE, MMM d", timeZone: location.timeZone))
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.mutedForeground)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
