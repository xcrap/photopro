import SwiftUI

struct EclipsesTab: View {
    let category: EclipseCategory
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(WeatherStore.self) private var weather
    @State private var visibleOnly = true

    private struct Result: Identifiable {
        let eclipse: EclipseEvent
        let visibility: Double
        var id: String { eclipse.id }
    }

    private var results: [Result] {
        let events = EclipseCalculator.getUpcomingEclipses(
            lunarData: category == .lunar ? EclipseCalculator.loadLunarEclipses() : [],
            solarData: category == .solar ? EclipseCalculator.loadSolarEclipses() : [],
            yearsRange: settings.eclipseYearsRange, now: plan.eventsStart(in: location.timeZone)
        )
        return events.compactMap { event in
            let visibility = EclipseCalculator.getVisibilityForLocation(event, lat: location.latitude, lon: location.longitude)
            if visibleOnly && visibility <= 0 { return nil }
            return Result(eclipse: event, visibility: visibility)
        }
    }

    var body: some View {
        let items = results
        LazyVStack(alignment: .leading, spacing: Theme.spacingLG) {
            Toggle("Visible from \(location.displayName)", isOn: $visibleOnly)
                .tint(Theme.eclipseAccent)
            if items.isEmpty {
                ContentUnavailableView {
                    Label("No matching eclipses", systemImage: "moon.circle")
                } description: {
                    Text("Try a longer date range in Settings.")
                } actions: {
                    if visibleOnly { Button("Check all locations") { visibleOnly = false } }
                }
            } else {
                ForEach(items) { result in
                    card(result)
                }
            }
        }
    }

    private func card(_ result: Result) -> some View {
        let eclipse = result.eclipse
        let zone = location.timeZone
        let time = Formatting.formatTime(eclipse.date, format: settings.timeFormat, timeZone: zone)
        let score = weather.getScoreForTime(eclipse.date, profile: category == .solar ? .sunset : .night)
        return VStack(alignment: .leading, spacing: Theme.spacingMD) {
            Text(Formatting.formatDate(eclipse.date, timeZone: zone))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.eclipseAccent)
            Text("\(eclipse.type.rawValue.capitalized) \(category.rawValue) eclipse")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Peak at \(time) \(Formatting.timeZoneAbbreviation(zone, at: eclipse.date))")
            ProgressView(value: result.visibility, total: 100) {
                Text("Estimated visibility \(Int(result.visibility.rounded()))%")
            }
            .tint(Theme.eclipseAccent)
            Text(eclipse.description).foregroundStyle(Theme.mutedForeground)
            Text("Duration \(eclipse.duration), magnitude \(String(format: "%.2f", eclipse.magnitude))")
                .foregroundStyle(Theme.primary)
            if let score { WeatherBadge(conditions: score, showRating: true) }
            NavigationLink(value: ShotMap(time: eclipse.date, body: category == .solar ? .sun : .moon)) {
                Label("View peak on map", systemImage: "map").frame(minHeight: 44)
            }
        }
        .font(.subheadline)
        .surfaceCard(accent: Theme.eclipseAccent)
    }
}
