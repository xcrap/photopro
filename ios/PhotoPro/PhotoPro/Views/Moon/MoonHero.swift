import SunCalc
import SwiftUI

/// The Moon itself, when it rises and sets and where, and how it changes over the coming week.
struct MoonHero: View {
    let date: Date
    let moon: MoonData
    let phase: String
    let full: FullMoonEvent?
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(\.compactPhone) private var compact
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var nightWidth: CGFloat = 46

    private var zone: TimeZone { location.timeZone }

    var body: some View {
        VStack(spacing: Theme.spacingLG) {
            MoonDisc(phase: moon.phase, size: compact ? 150 : 196, litTilt: moon.tiltAngle, axisTilt: moon.axisTilt)
                .padding(.vertical, Theme.spacingXS)
            title
            tiles
            week
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - What it is

    private var title: some View {
        let isFullNight = full.map {
            FullMoonNight.contains(date, of: $0.date, live: plan.isLive, moon: moon,
                                   latitude: location.latitude, longitude: location.longitude, in: zone)
        } ?? false
        let name = full?.isSupermoon == true ? "Supermoon" : "Full moon"
        let sunset = SunCalculator.getSunTimes(date: date, lat: location.latitude, lon: location.longitude, timeZone: zone).sunset
        return VStack(spacing: Theme.spacingXS) {
            Text(isFullNight ? (plan.isLive ? "\(name) tonight" : name) : phase)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(detail(isFullNight: isFullNight))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.primary)
            if let gap = FullMoonNight.riseAgainstSunset(moon, sunset: sunset, now: plan.isLive ? date : nil) {
                Text(gap)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.sunAccent)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func detail(isFullNight: Bool) -> String {
        let lit = "\(Int(moon.illumination.rounded()))% lit"
        guard isFullNight, let full, !plan.isLive || full.date > plan.now else { return lit }
        return "\(lit), \(FullMoonNight.exactTime(of: full.date, on: date, format: settings.timeFormat, timeZone: zone))"
    }

    // MARK: - Rise and set

    private var tiles: some View {
        let crossings = MoonCalculator.getUpcomingCrossings(from: plan.eventsStart(in: zone), live: plan.isLive,
                                                            lat: location.latitude, lon: location.longitude, timeZone: zone)
        let columns = Array(repeating: GridItem(.flexible(), spacing: Theme.spacingMD), count: typeSize >= .xxLarge ? 1 : 2)
        return VStack(alignment: .leading, spacing: Theme.spacingSM) {
            LazyVGrid(columns: columns, spacing: Theme.spacingMD) {
                ForEach(crossings) { tile($0) }
            }
            if let missing = missing(crossings) {
                Label(missing, systemImage: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle(Theme.moonAccent)
            }
        }
    }

    /// Why the day, or the next two on a live one, has no moonrise or no moonset.
    private func missing(_ crossings: [MoonCrossing]) -> String? {
        let rises = crossings.contains(where: \.isRise), sets = crossings.contains { !$0.isRise }
        guard !(rises && sets) else { return nil }
        let span = plan.isLive ? "before tomorrow ends" : "this day"
        guard rises || sets else { return moon.riseSetNotice ?? "No moonrise or moonset \(span)" }
        return "No \(rises ? "moonset" : "moonrise") \(span)"
    }

    private func tile(_ crossing: MoonCrossing) -> some View {
        let azimuth = PlannerRays.moonPosition(at: crossing.time, lat: location.latitude, lon: location.longitude).azimuth
        let isToday = AstroDateHelper.isSameDay(crossing.time, date, in: zone)
        let title = crossing.isRise ? "Rises" : "Sets"
        return NavigationLink(value: ShotMap(time: crossing.time, body: .moon)) {
            // The smaller gap keeps "12:34 AM" on one line on a small phone.
            HStack(spacing: Theme.spacingSM) {
                Bearing(azimuth: azimuth)
                VStack(alignment: .leading, spacing: 1) {
                    Text(isToday ? title : "\(title) \(Formatting.string(from: crossing.time, pattern: "EEE", timeZone: zone))")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.moonAccent)
                    Text(Formatting.formatForecastTime(crossing.time, format: settings.timeFormat, timeZone: zone))
                        .font(.headline.monospacedDigit())
                    Text(Formatting.formatAzimuth(azimuth))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.mutedForeground)
                }
                .multilineTextAlignment(.leading)
            }
            .padding(.vertical, Theme.spacingSM)
            .observatoryPanel(inset: Theme.spacingMD)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(crossing.isRise ? "Moonrise" : "Moonset"), \(Formatting.formatDateTime(crossing.time, format: settings.timeFormat, timeZone: zone))")
        .accessibilityValue(Formatting.formatAzimuth(azimuth))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Show on the map")
        .accessibilityIdentifier(crossing.isRise ? "moonrise" : "moonset")
    }

    // MARK: - The coming nights

    private var week: some View {
        let noon = AstroDateHelper.localNoon(for: date, in: zone)
        // South of the equator the Moon stands on its head.
        let turn = location.latitude < 0 ? 180.0 : 0
        let nights = HStack(spacing: 0) {
            ForEach(1..<8) { offset in
                let night = AstroDateHelper.addDays(offset, to: noon, in: zone).addingTimeInterval(10 * 3600)
                let light = SunCalc.getMoonIllumination(timeAndDate: night)
                let lit = "\(Int((light.fraction * 100).rounded()))%"
                VStack(spacing: 5) {
                    Text(Formatting.string(from: night, pattern: "EEE", timeZone: zone)).foregroundStyle(Theme.primary)
                    MoonDisc(phase: light.phase, size: 32, litTilt: turn, axisTilt: turn)
                    Text(lit).foregroundStyle(Theme.mutedForeground)
                }
                .font(.caption.monospacedDigit())
                .frame(minWidth: isWide ? nightWidth + 14 : nil, maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Formatting.formatWeekdayDate(night, timeZone: zone)), \(lit) lit")
            }
        }
        return Group {
            if isWide { ScrollView(.horizontal) { nights } } else { nights }
        }
        .padding(.vertical, Theme.spacingSM)
        .observatoryPanel(inset: Theme.spacingXS)
    }

    private var isWide: Bool { typeSize >= .xxLarge }
}

/// A direction on a small compass with north at the top.
private struct Bearing: View {
    let azimuth: Double

    var body: some View {
        ZStack {
            Circle().strokeBorder(Theme.moonAccent.opacity(0.25), lineWidth: 1.5)
            Capsule().fill(Theme.primary).frame(width: 2, height: 6).offset(y: -18)
            Image(systemName: "location.north.fill")
                .font(.system(size: 14))
                .foregroundStyle(Theme.moonAccent)
                .rotationEffect(.degrees(azimuth))
        }
        .frame(width: 42, height: 42)
        .accessibilityHidden(true)
    }
}
