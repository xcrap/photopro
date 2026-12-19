import SwiftUI

struct MoonCurrentTab: View {
    private var selectedDate: Date { plan.date(in: locationStore.timeZone) }
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var locationStore
    @Environment(SettingsStore.self) private var settingsStore

    private var moonData: MoonData {
        MoonCalculator.getMoonData(
            date: selectedDate, lat: locationStore.latitude, lon: locationStore.longitude, timeZone: locationStore.timeZone
        )
    }

    var body: some View {
        let moon = moonData

        VStack(spacing: Theme.spacingXL) {
            VStack(spacing: Theme.spacingMD) {
                MoonPhaseIcon(phase: moon.phase, size: 120, tiltAngle: moon.tiltAngle)
                    .accessibilityHidden(true)
                Text(moon.phaseName)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(Theme.foreground)
                Text("\(Int(moon.illumination.rounded()))% illuminated")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 0) {
                let time = Formatting.formatTime(selectedDate, format: settingsStore.timeFormat, timeZone: locationStore.timeZone)
                Label(plan.isLive ? "Live at \(time)" : "Position at \(time)", systemImage: "scope")
                    .font(.headline)
                    .foregroundStyle(Theme.moonAccent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, Theme.spacingSM)
                InfoRow(icon: "calendar", label: "Age", value: String(format: "%.1f days", moon.age))
                Divider().opacity(0.1)
                InfoRow(icon: "arrow.left.and.right", label: "Distance", value: Formatting.formatDistance(moon.distance),
                        sublabel: moon.distance < MoonEphemeris.supermoonDistanceKm ? "Supermoon distance" : nil)
                Divider().opacity(0.1)
                InfoRow(icon: "mountain.2", label: "Altitude", value: Formatting.formatDegrees(moon.altitude))
                Divider().opacity(0.1)
                InfoRow(icon: "safari", label: "Azimuth", value: "\(Formatting.formatDegrees(moon.azimuth)) \(Formatting.formatAzimuthDirection(moon.azimuth))")

                Divider().opacity(0.1)
                InfoRow(icon: "arrow.up", label: "Moonrise",
                        value: Formatting.formatTime(moon.moonrise, format: settingsStore.timeFormat, timeZone: locationStore.timeZone),
                        sublabel: moon.moonrise == nil ? "No moonrise this day" : nil)
                Divider().opacity(0.1)
                InfoRow(icon: "arrow.down", label: "Moonset",
                        value: Formatting.formatTime(moon.moonset, format: settingsStore.timeFormat, timeZone: locationStore.timeZone),
                        sublabel: moon.moonset == nil ? "No moonset this day" : nil)
            }
            .surfaceCard(accent: Theme.moonAccent)
        }
    }
}
