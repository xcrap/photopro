import SwiftUI

struct MoonCurrentTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(\.compactPhone) private var compact
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let zone = location.timeZone
        let date = plan.date(in: zone)
        let moon = MoonCalculator.getMoonData(date: date, lat: location.latitude, lon: location.longitude, timeZone: zone)
        let full = FullMoonFinder.findFullMoons(startDate: plan.moonsStart(in: zone), months: 2, timeZone: zone).first
        let phase = String(moon.phaseName.prefix(1)) + moon.phaseName.dropFirst().lowercased()

        VStack(alignment: .leading, spacing: 0) {
            ObservatoryDial(
                title: "Illumination", symbol: "moon.fill",
                value: "\(Int(moon.illumination.rounded()))%", detail: phase,
                progress: min(1, max(0, moon.illumination / 100)), accent: Theme.moonAccent
            )

            ObservatoryHeading("Moon times")
            eventRows("Moonrise", symbol: "moonrise", times: moon.moonrises, missing: moon.riseSetNotice)
            ObservatoryDivider()
            eventRows("Moonset", symbol: "moonset", times: moon.moonsets, missing: moon.riseSetNotice)
            if let full {
                let passed = plan.isLive ? MoonInstant.passed(full.date, now: plan.now, format: settings.timeFormat, timeZone: zone) : nil
                ObservatoryDivider()
                eventRow(passed == nil ? "Next full moon" : "Full moon", symbol: "moon.circle", time: full.date,
                         value: passed ?? Formatting.formatDateShort(full.date, timeZone: zone))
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
                }
                .observatoryPanel()
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Show the Moon on the map at \(time(date))")

            ObservatoryHeading("Moon phase", aside: plan.isLive ? "Live at \(time(date))" : time(date))
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingSM))
                : AnyLayout(HStackLayout(spacing: Theme.spacingLG))
            layout {
                MoonPhaseIcon(phase: moon.phase, size: compact ? 76 : 96, tiltAngle: moon.tiltAngle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.spacingXS) {
                    Text(phase).font(Theme.headlineFont)
                    if let age = moon.age {
                        let amount = age < 1 ? Formatting.formatDuration(minutes: age * 1440)
                                             : String(format: "%.1f days", age)
                        Text("Age \(amount)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Theme.primary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    private func time(_ date: Date?) -> String {
        Formatting.formatTime(date, format: settings.timeFormat, timeZone: location.timeZone)
    }

    /// Two moonrises or moonsets can fall in one day at high latitudes; each gets a row.
    @ViewBuilder
    private func eventRows(_ title: String, symbol: String, times: [Date], missing: String?) -> some View {
        if times.isEmpty {
            eventRow(title, symbol: symbol, time: nil, missing: missing)
        } else {
            ForEach(times, id: \.self) { date in
                if date != times.first { ObservatoryDivider() }
                eventRow(title, symbol: symbol, time: date)
            }
        }
    }

    @ViewBuilder
    private func eventRow(_ title: String, symbol: String, time date: Date?, value: String? = nil, missing: String? = nil) -> some View {
        if let date {
            NavigationLink(value: ShotMap(time: date, body: .moon)) {
                ObservatoryRow(title, value: value ?? time(date), symbol: symbol, accent: Theme.moonAccent)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Show on the map at \(time(date))")
        } else {
            ObservatoryRow(title, value: time(nil), symbol: symbol, accent: Theme.moonAccent,
                           note: missing ?? "No \(title.lowercased()) this day")
        }
    }
}
