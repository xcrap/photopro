import SwiftUI

/// Colours shared by the map rays, the legend and the terrain rows.
enum PlannerColors {
    static let sunrise = Color(red: 0.94, green: 0.64, blue: 0.01)   // #f0a202
    static let sunset = Color(red: 0.89, green: 0.32, blue: 0.17)    // #e2522b
    static let sunNow = Color(red: 1.0, green: 0.82, blue: 0.25)     // #ffd23f
    static let sunBelow = Color(red: 0.45, green: 0.55, blue: 0.78)
    static let moonrise = Color(red: 0.49, green: 0.83, blue: 0.99)  // #7dd3fc
    static let moonset = Color(red: 0.65, green: 0.55, blue: 0.98)   // #a78bfa
    static let moonNow = Color(red: 0.95, green: 0.96, blue: 0.98)   // #f1f5f9
    static let moonBelow = Color(red: 0.58, green: 0.64, blue: 0.72) // #94a3b8
    static let sunPath = Color(red: 0.98, green: 0.80, blue: 0.08)   // #facc15
    static let moonPath = Color(red: 0.66, green: 0.72, blue: 0.85)  // #a8b8d8
    static let sunDisc = Color(red: 0.96, green: 0.62, blue: 0.04)   // #f59e0b
    static let moonDisc = Color(red: 0.89, green: 0.91, blue: 0.94)  // #e2e8f0

    static func color(for kind: PlannerEvent.Kind) -> Color {
        switch kind {
        case .sunrise: return sunrise
        case .sunset: return sunset
        case .sunNow: return sunNow
        case .sunBelow: return sunBelow
        case .moonrise: return moonrise
        case .moonset: return moonset
        case .moonNow: return moonNow
        case .moonBelow: return moonBelow
        }
    }
}

/// Real first/last light over the terrain skyline for one local day.
struct TerrainLightSummary: Sendable {
    let sun: TerrainHorizon.Light
    let moon: TerrainHorizon.Light
    let sunrise: Date?
    let sunset: Date?
    /// The skyline where the Sun appears and disappears.
    let riseSkyline: (angle: Double, distance: Double, sea: Bool)?
    let setSkyline: (angle: Double, distance: Double, sea: Bool)?

    @concurrent
    static func calculate(profile: HorizonProfile, day: Date, timeZone: TimeZone) async -> Self {
        Self(profile: profile, day: day, timeZone: timeZone)
    }

    init(profile: HorizonProfile, day: Date, timeZone: TimeZone) {
        let lat = profile.latitude, lon = profile.longitude
        sun = TerrainHorizon.light(.sun, on: day, profile: profile, timeZone: timeZone)
        moon = TerrainHorizon.light(.moon, on: day, profile: profile, timeZone: timeZone)
        let local = LocalSunDay(day: PlannerDay(containing: day, in: timeZone), lat: lat, lon: lon)
        // A ridge can move a sunset from just after midnight into the previous evening.
        // Match each change to its nearest flat crossing, even across a date boundary.
        func reference(_ key: KeyPath<SunTimes, Date?>, near change: Date?) -> Date? {
            guard let change else { return nil }
            let crossings = local.samples.compactMap { $0[keyPath: key] }
            guard let nearest = crossings.min(by: { abs($0.timeIntervalSince(change)) < abs($1.timeIntervalSince(change)) }),
                  abs(nearest.timeIntervalSince(change)) < 12 * 3600 else { return nil }
            return nearest
        }
        sunrise = reference(\.sunrise, near: sun.first)
        sunset = reference(\.sunset, near: sun.last)
        func skyline(_ time: Date?) -> (Double, Double, Bool)? {
            guard !profile.isPartial, let time else { return nil }
            let az = PlannerRays.sunAzimuth(at: time, lat: lat, lon: lon)
            return (profile.skyline(atAzimuth: az), profile.skylineDistance(atAzimuth: az), profile.skylineIsSea(atAzimuth: az))
        }
        // The ridge that delays the light stands where the Sun clears it, not where it would rise.
        riseSkyline = skyline(sun.first)
        setSkyline = skyline(sun.last)
    }

    /// Minutes first light comes after sunrise (negative: before).
    var riseDelayMinutes: Int? {
        guard let first = sun.first, let rise = sunrise else { return nil }
        return Formatting.minutes(from: rise, to: first)
    }

    /// Minutes last light comes before sunset (negative: after).
    var setLeadMinutes: Int? {
        guard let last = sun.last, let set = sunset else { return nil }
        return Formatting.minutes(from: last, to: set)
    }
}

struct TerrainRetryButton: View {
    @Environment(HorizonStore.self) private var horizonStore
    @Environment(LocationStore.self) private var locationStore

    var body: some View {
        Button(horizonStore.isRetrying ? "Retrying terrain…" : "Retry terrain") {
            Task {
                await horizonStore.load(latitude: locationStore.latitude, longitude: locationStore.longitude, retry: true)
            }
        }
        .font(Theme.captionFont.weight(.semibold))
        .frame(minHeight: 44)
        .disabled(horizonStore.isRetrying)
    }
}

/// On steep ground the elevation data cannot tell the top of a cliff from its foot. The app picks the
/// likely one and the user can correct it.
struct StandingPicker: View {
    let profile: HorizonProfile
    @Environment(HorizonStore.self) private var horizonStore

    var body: some View {
        if let standing = profile.standing, let other = profile.alternatives.first {
            let high = standing == .high ? profile : other, low = standing == .high ? other : profile
            VStack(alignment: .leading, spacing: Theme.spacingSM) {
                Text("The ground is steep here. Where do you stand?")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.primary)
                Picker("Where you stand", selection: Binding { standing } set: { horizonStore.stand($0) }) {
                    Text("Top, \(Int(high.elevation.rounded())) m").tag(HorizonProfile.Standing.high)
                    Text("Bottom, \(Int(low.elevation.rounded())) m").tag(HorizonProfile.Standing.low)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("standing")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct TerrainUnavailableView: View {
    @Environment(LocationStore.self) private var locationStore

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacingXS) {
            if abs(locationStore.latitude) > ElevationMosaic.maxLatitude {
                Text("This latitude is outside the elevation map.")
                    .foregroundStyle(Theme.mutedForeground)
            } else {
                Text("Elevation data is unavailable right now.")
                    .foregroundStyle(Theme.mutedForeground)
                TerrainRetryButton()
            }
        }
        .font(Theme.captionFont)
    }
}

/// Keep the expensive daily scans independent of the map's clock and camera.
struct TerrainDayRows: View {
    let profile: HorizonProfile
    let day: Date
    let timeZone: TimeZone
    let timeFormat: TimeFormat
    var parts: Set<TerrainLightRows.Part> = [.sun, .moon]

    @Environment(LocationStore.self) private var locationStore
    @State private var result: (key: DayKey, summary: TerrainLightSummary)?

    private struct DayKey: Equatable {
        let profileID: UUID
        let start: Date
        let timeZone: TimeZone
    }

    var body: some View {
        let key = DayKey(profileID: profile.id, start: AstroDateHelper.localMidnight(for: day, in: timeZone), timeZone: timeZone)
        VStack(alignment: .leading, spacing: Theme.spacingSM) {
            if let result, result.key == key {
                TerrainLightRows(summary: result.summary, timeZone: timeZone, timeFormat: timeFormat, parts: parts)
            } else {
                ProgressView("Calculating light…")
                    .font(Theme.captionFont)
            }
            StandingPicker(profile: profile)
            if locationStore.isApproximate {
                Text("Your location is approximate, so light times are estimates. Place the pin on the map for exact times.")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.mutedForeground)
            }
            if profile.isPartial {
                Text("Some terrain data is missing. Light times are estimates.")
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.mutedForeground)
                if profile.hasMissingTiles { TerrainRetryButton() }
            }
        }
        .task(id: key) {
            guard result?.key != key else { return }
            let summary = await TerrainLightSummary.calculate(profile: profile, day: key.start, timeZone: timeZone)
            guard !Task.isCancelled else { return }
            result = (key, summary)
        }
    }
}

/// Rows for the terrain first/last light, shared by the Sun tab card and the map planner.
struct TerrainLightRows: View {
    enum Part { case sun, moon }

    let summary: TerrainLightSummary
    let timeZone: TimeZone
    let timeFormat: TimeFormat
    var parts: Set<Part> = [.sun, .moon]

    private func time(_ date: Date?) -> String {
        Formatting.formatTime(date, format: timeFormat, timeZone: timeZone)
    }

    private func skylineText(_ skyline: (angle: Double, distance: Double, sea: Bool)?) -> String? {
        guard let skyline else { return nil }
        let where_ = skyline.sea ? "sea horizon" : String(format: "%.1f km away", skyline.distance / 1000)
        return "Skyline \(Formatting.formatDegrees(skyline.angle)) · " + where_
    }

    var body: some View {
        VStack(spacing: 0) {
            if parts.contains(.sun) {
                if summary.sun.visibleAllDay {
                    InfoRow(icon: "sun.max", label: "Direct sunlight", value: "All day")
                } else if summary.sun.first == nil && summary.sun.last == nil {
                    InfoRow(icon: "mountain.2", label: "Direct sunlight", value: "—",
                            sublabel: "The Sun doesn't clear the terrain this day")
                } else {
                    InfoRow(icon: "sunrise", label: "First direct sun", value: time(summary.sun.first),
                            sublabel: delayText(summary.riseDelayMinutes, suffix: "sunrise", after: true)
                                .map { [$0, skylineText(summary.riseSkyline)].compactMap { $0 }.joined(separator: " · ") })
                    Divider().opacity(0.1)
                    InfoRow(icon: "sunset", label: "Last direct sun", value: time(summary.sun.last),
                            sublabel: delayText(summary.setLeadMinutes, suffix: "sunset", after: false)
                                .map { [$0, skylineText(summary.setSkyline)].compactMap { $0 }.joined(separator: " · ") })
                }
            }
            if parts == [.sun, .moon] {
                Divider().opacity(0.1)
            }
            if parts.contains(.moon) {
                if summary.moon.first == nil && summary.moon.last == nil {
                    InfoRow(icon: "moon", label: "Moon above terrain", value: summary.moon.visibleAllDay ? "All day" : "Never")
                } else {
                    InfoRow(icon: "moonrise", label: "Moon clears the terrain", value: time(summary.moon.first))
                    Divider().opacity(0.1)
                    InfoRow(icon: "moonset", label: "Moon drops behind the terrain", value: time(summary.moon.last))
                }
            }
        }
    }

    private func delayText(_ minutes: Int?, suffix: String, after: Bool) -> String? {
        guard let minutes else { return nil }
        if minutes == 0 { return "Same as \(suffix)" }
        let later = after ? minutes > 0 : minutes < 0
        return "\(abs(minutes)) min \(later ? "after" : "before") \(suffix)"
    }
}

/// "Real horizon" card for the Sun tab: when direct light actually reaches the spot.
struct TerrainHorizonCard: View {
    let date: Date

    @Environment(LocationStore.self) private var locationStore
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(HorizonStore.self) private var horizonStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("Real Horizon", systemImage: "mountain.2.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.sunAccent)
                .padding(.bottom, Theme.spacingMD)

            switch horizonStore.state(for: locationStore.terrainKey) {
            case .idle, .loading:
                HStack(spacing: Theme.spacingSM) {
                    ProgressView()
                    Text("Reading terrain…")
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.mutedForeground)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Theme.spacingSM)
            case .failed:
                TerrainUnavailableView()
            case .loaded(let profile):
                let timeZone = locationStore.timeZone
                TerrainDayRows(
                    profile: profile, day: date,
                    timeZone: timeZone,
                    timeFormat: settingsStore.timeFormat,
                    parts: [.sun]
                )
                Text("Ground \(Int(profile.elevation.rounded())) m. Elevation data excludes trees and buildings.")
                    .font(Theme.caption2Font)
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(.top, Theme.spacingSM)
            }
        }
        .surfaceCard(accent: Theme.sunAccent)
        .task(id: locationStore.terrainKey) {
            await horizonStore.load(latitude: locationStore.latitude, longitude: locationStore.longitude)
        }
    }
}
