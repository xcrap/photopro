import SwiftUI

struct MoonCurrentTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let zone = location.timeZone
        let date = plan.date(in: zone)
        let moon = MoonCalculator.getMoonData(date: date, lat: location.latitude, lon: location.longitude, timeZone: zone)
        let full = FullMoonFinder.findFullMoons(startDate: plan.moonsStart(in: zone), months: 2, timeZone: zone).first
        let phase = String(moon.phaseName.prefix(1)) + moon.phaseName.dropFirst().lowercased()

        VStack(alignment: .leading, spacing: 0) {
            MoonHero(date: date, moon: moon, phase: phase, full: full)
            if let full {
                let passed = plan.isLive ? MoonInstant.passed(full.date, now: plan.now, format: settings.timeFormat, timeZone: zone) : nil
                NavigationLink(value: ShotMap(time: full.date, body: .moon)) {
                    ObservatoryRow(passed == nil ? "Next full moon" : "Full moon",
                                   value: passed ?? Formatting.formatDateTime(full.date, format: settings.timeFormat, timeZone: zone),
                                   symbol: "moon.circle", accent: Theme.moonAccent, note: full.folkName)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Show on the map at \(time(full.date))")
                .observatoryPanel()
                .padding(.top, Theme.spacingLG)
            }

            ObservatoryHeading(plan.isLive ? "Current position" : "Position at \(time(date))")
            NavigationLink(value: ShotMap(time: date, body: .moon)) {
                VStack(spacing: 0) {
                    ObservatoryRow("Azimuth", value: Formatting.formatAzimuth(moon.azimuth, decimals: 1),
                                   symbol: "scope", accent: Theme.moonAccent, compact: true)
                    ObservatoryRow("Altitude", value: Formatting.formatDegrees(moon.altitude),
                                   symbol: "mountain.2", accent: Theme.moonAccent, compact: true)
                    ObservatoryRow("Distance", value: Formatting.formatDistance(moon.distance),
                                   symbol: "arrow.left.and.right", accent: Theme.moonAccent,
                                   note: moon.distance < MoonEphemeris.supermoonDistanceKm
                                       ? (moon.isNearFull ? "Supermoon distance" : "Near perigee") : nil,
                                   compact: true)
                    if let age = moon.age {
                        ObservatoryRow("Age", value: age < 1 ? Formatting.formatDuration(minutes: age * 1440) : String(format: "%.1f days", age),
                                       symbol: "clock", accent: Theme.moonAccent, note: "Since the new moon", compact: true)
                    }
                }
                .observatoryPanel()
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Show the Moon on the map at \(time(date))")
        }
    }

    private func time(_ date: Date) -> String {
        Formatting.formatTime(date, format: settings.timeFormat, timeZone: location.timeZone)
    }
}
