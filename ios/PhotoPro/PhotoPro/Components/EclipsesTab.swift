import SwiftUI

struct EclipsesTab: View {
    let category: EclipseCategory
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(WeatherStore.self) private var weather
    @State private var visibleOnly = true

    private var results: [EclipseCalculator.Observation] {
        let events = category == .lunar ? EclipseCalculator.loadLunarEclipses() : EclipseCalculator.loadSolarEclipses()
        return EclipseCalculator.upcoming(events, yearsRange: settings.eclipseYearsRange,
                                          now: plan.eventsStart(in: location.timeZone),
                                          lat: location.latitude, lon: location.longitude, visibleOnly: visibleOnly)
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

    private func card(_ result: EclipseCalculator.Observation) -> some View {
        let eclipse = result.eclipse
        let zone = location.timeZone
        let time = Formatting.formatTime(result.instant, format: settings.timeFormat, timeZone: zone)
        let abbreviation = Formatting.timeZoneAbbreviation(zone, at: result.instant)
        let score = result.visibility > 0 ? weather.getScoreForTime(result.instant, profile: .clearSky) : nil
        return VStack(alignment: .leading, spacing: Theme.spacingMD) {
            Text(Formatting.formatDate(result.instant, timeZone: zone))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.eclipseAccent)
            Text(title(result))
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            if let local = result.local {
                Text("Local peak at \(time) \(abbreviation)")
                caption("Estimated visibility from \(times(local.start, local.end, near: local.peak))")
            } else if let lunar = result.lunar {
                Text(bestMoment(lunar, greatest: eclipse.date, time: "\(time) \(abbreviation)"))
                // With the Moon up throughout, the phase times below say the same.
                if lunar.visibility < 100 || lunar.type == .penumbral {
                    caption("Estimated visibility from \(times(lunar.start, lunar.end, near: lunar.peak))")
                }
            } else {
                Text("Global peak at \(time) \(abbreviation)")
            }
            if let partial = eclipse.partialPhase {
                caption("Partial phase from \(times(partial.start, partial.end, near: result.instant))")
            }
            if let total = eclipse.totalPhase {
                caption("Total phase from \(times(total.start, total.end, near: result.instant))")
                if result.lunar?.type == .partial {
                    caption("The Moon is below the horizon here during the total phase.")
                }
            }
            ProgressView(value: result.visibility, total: 100) {
                Text(visibilityLabel(result))
            }
            .tint(Theme.eclipseAccent)
            if result.local?.nearPathLimit == true {
                caption("Near the edge of the central path. Confirm your exact spot on a detailed path map.")
            }
            if EclipseCalculator.isTooFaintToSee(eclipse) {
                Label("Too slight to notice with the eye", systemImage: "eye.slash")
                    .foregroundStyle(Theme.sunAccent)
            }
            if let score { EventWeatherBadge(conditions: score) }
            NavigationLink(value: ShotMap(time: result.instant, body: category == .solar ? .sun : .moon)) {
                Label(mapLabel(result), systemImage: "map")
                    .frame(minHeight: 44)
            }
            Text(eclipse.description).foregroundStyle(Theme.mutedForeground)
            Text(globalFacts(eclipse))
                .foregroundStyle(Theme.primary)
        }
        .font(.subheadline)
        .surfaceCard(accent: Theme.eclipseAccent)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(Theme.captionFont)
            .foregroundStyle(Theme.mutedForeground)
    }

    /// "start to end", with the date of a time that falls on another day than the card's.
    private func times(_ start: Date, _ end: Date, near instant: Date) -> String {
        let zone = location.timeZone
        func label(_ date: Date) -> String {
            if AstroDateHelper.isSameDay(date, instant, in: zone) {
                return Formatting.formatForecastTime(date, format: settings.timeFormat, timeZone: zone)
            }
            return Formatting.formatDateTime(date, format: settings.timeFormat, timeZone: zone)
        }
        return "\(label(start)) to \(label(end))"
    }

    /// The Moon can rise after greatest eclipse or set before it.
    private func bestMoment(_ lunar: LunarEclipse, greatest: Date, time: String) -> String {
        if lunar.peak > greatest { return "Best at \(time), as the Moon rises" }
        if lunar.peak < greatest { return "Best at \(time), as the Moon sets" }
        return "Peak at \(time)"
    }

    private func mapLabel(_ result: EclipseCalculator.Observation) -> String {
        if result.local == nil && result.lunar == nil { return "View global peak on map" }
        if let lunar = result.lunar, lunar.peak != result.eclipse.date { return "View best moment on map" }
        return "View peak on map"
    }

    private func title(_ result: EclipseCalculator.Observation) -> String {
        if let type = result.local?.type ?? result.lunar?.type {
            return "\(type.rawValue.capitalized) \(category.rawValue) eclipse here"
        }
        return "\(result.eclipse.type.rawValue.capitalized) \(category.rawValue) eclipse"
    }

    /// Solar: the share of the Sun covered. Lunar: the share of the partial and total phases, or of
    /// a penumbral eclipse, with the Moon up.
    private func visibilityLabel(_ result: EclipseCalculator.Observation) -> String {
        let percent = Int(result.visibility.rounded())
        switch category {
        case .solar:
            guard let local = result.local else { return "Not visible here" }
            if percent == 0 { return "Less than 1% of the Sun covered" }
            if percent == 100 && local.type != .total { return "Over 99% of the Sun covered" }
            return "About \(percent)% of the Sun covered"
        case .lunar:
            guard result.lunar != nil else { return "Not visible here" }
            let share = percent == 0 ? "less than 1%" : "\(percent)%"
            let span = switch result.eclipse.type {
            case .total: "partial and total phases"
            case .partial: "partial phase"
            default: "eclipse"
            }
            return "Moon above the horizon for \(share) of the \(span)"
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
        case (.lunar, .penumbral):
            return "Duration \(eclipse.duration), magnitude \(magnitude)"
        case (.lunar, _):
            return "Duration \(eclipse.duration) with the faint penumbral phases, magnitude \(magnitude)"
        }
    }
}
