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
        let localType: EclipseType
        /// The place is inside a path region, which is only a rough outline of the central path.
        let roughPath: Bool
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
            let localType = EclipseCalculator.localType(event, lat: location.latitude, lon: location.longitude)
            let roughPath = EclipseCalculator.isRoughPathMatch(event, lat: location.latitude, lon: location.longitude)
            return Result(eclipse: event, visibility: visibility, localType: localType, roughPath: roughPath)
        }
    }

    var body: some View {
        let items = results
        let zone = location.timeZone
        let dataEnd = EclipseCalculator.dataEnd(
            for: category, yearsRange: settings.eclipseYearsRange, now: plan.eventsStart(in: zone)
        )
        let coverage = dataEnd.map {
            "Bundled data covers \(category.rawValue) eclipses through \(Formatting.formatDate($0, timeZone: zone))."
        }
        LazyVStack(alignment: .leading, spacing: Theme.spacingLG) {
            Toggle("Visible from \(location.displayName)", isOn: $visibleOnly)
                .tint(Theme.eclipseAccent)
            if items.isEmpty {
                ContentUnavailableView {
                    Label("No matching eclipses", systemImage: "moon.circle")
                } description: {
                    Text(coverage ?? "Try a longer date range in Settings.")
                } actions: {
                    if visibleOnly { Button("Check all locations") { visibleOnly = false } }
                }
            } else {
                ForEach(items) { result in
                    card(result)
                }
                if let coverage {
                    Text(coverage)
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
        }
    }

    private func card(_ result: Result) -> some View {
        let eclipse = result.eclipse
        let zone = location.timeZone
        let time = Formatting.formatTime(eclipse.date, format: settings.timeFormat, timeZone: zone)
        let abbreviation = Formatting.timeZoneAbbreviation(zone, at: eclipse.date)
        let score = weather.getScoreForTime(eclipse.date, profile: .clearSky)
        return VStack(alignment: .leading, spacing: Theme.spacingMD) {
            Text(Formatting.formatDate(eclipse.date, timeZone: zone))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.eclipseAccent)
            Text(title(result))
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            if category == .solar {
                // The global instant: the local maximum needs Besselian elements, which the data lacks.
                VStack(alignment: .leading, spacing: Theme.spacingXS) {
                    Text("Greatest eclipse (global) at \(time) \(abbreviation)")
                    Text("The maximum here can differ by an hour or more.")
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.mutedForeground)
                }
            } else {
                Text("Peak at \(time) \(abbreviation)")
            }
            ProgressView(value: result.visibility, total: 100) {
                Text(visibilityLabel(result))
            }
            .tint(Theme.eclipseAccent)
            if result.roughPath {
                Text("This area is a rough outline of the central path, which is narrow. Check a path map for your exact spot.")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.mutedForeground)
            }
            if EclipseCalculator.isTooFaintToSee(eclipse) {
                Label("Too slight to notice with the eye", systemImage: "eye.slash")
                    .foregroundStyle(Theme.sunAccent)
            }
            Text(eclipse.description).foregroundStyle(Theme.mutedForeground)
            Text(globalFacts(eclipse))
                .foregroundStyle(Theme.primary)
            if let score { WeatherBadge(conditions: score, showRating: true) }
            NavigationLink(value: ShotMap(time: eclipse.date, body: category == .solar ? .sun : .moon)) {
                Label(category == .solar ? "View greatest eclipse on map" : "View peak on map", systemImage: "map")
                    .frame(minHeight: 44)
            }
        }
        .font(.subheadline)
        .surfaceCard(accent: Theme.eclipseAccent)
    }

    /// A total or annular solar eclipse is partial outside its central path.
    private func title(_ result: Result) -> String {
        let eclipse = result.eclipse
        if category == .solar && result.visibility > 0 && result.localType != eclipse.type {
            return "Partial solar eclipse here"
        }
        return "\(eclipse.type.rawValue.capitalized) \(category.rawValue) eclipse"
    }

    /// Solar: the share of the Sun covered. Lunar: the share of the eclipse with the Moon up.
    private func visibilityLabel(_ result: Result) -> String {
        let percent = Int(result.visibility.rounded())
        switch category {
        case .solar: return percent > 0 ? "Sun covered here: about \(percent)%" : "Not visible here"
        case .lunar: return "Moon above the horizon for \(percent)% of the eclipse"
        }
    }

    /// Duration and magnitude describe the whole eclipse, not this location.
    private func globalFacts(_ eclipse: EclipseEvent) -> String {
        let magnitude = String(format: "%.2f", eclipse.magnitude)
        switch (eclipse.category, eclipse.type) {
        case (.solar, .total):
            return "Totality lasts up to \(eclipse.duration) on the centre line, magnitude \(magnitude)"
        case (.solar, .annular):
            return "Annularity lasts up to \(eclipse.duration) on the centre line, magnitude \(magnitude)"
        case (.solar, .hybrid):
            return "The central phase lasts up to \(eclipse.duration) on the centre line, magnitude \(magnitude)"
        case (.solar, _):
            return "Lasts \(eclipse.duration) worldwide, magnitude \(magnitude) at greatest eclipse"
        case (.lunar, _):
            return "Duration \(eclipse.duration), magnitude \(magnitude)"
        }
    }
}
