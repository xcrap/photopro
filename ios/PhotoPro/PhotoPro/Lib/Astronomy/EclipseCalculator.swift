import Foundation
import SunCalc

enum EclipseCalculator {
    // MARK: - JSON Data Loading

    private struct SaoMiguelOverrides: Decodable, Sendable {
        var location: LocationBounds
        var solar: [String: Double]
        var lunar: [String: Double]

        struct LocationBounds: Decodable, Sendable {
            var name: String
            var bounds: EclipseBounds
        }
    }

    /// Loaded once, lazily and thread-safely (static `let`s). Failures are reported by `BundledData`.
    private static let overrides: SaoMiguelOverrides? =
        BundledData.load("azores-sao-miguel-eclipse-overrides", as: SaoMiguelOverrides.self)

    private static let solarEclipses: [EclipseEvent] = BundledData.loadArray("solar-eclipses", of: EclipseEvent.self)

    private static let lunarEclipses: [EclipseEvent] = BundledData.loadArray("lunar-eclipses", of: EclipseEvent.self)

    static func loadSolarEclipses() -> [EclipseEvent] { solarEclipses }

    static func loadLunarEclipses() -> [EclipseEvent] { lunarEclipses }

    /// The last eclipse in the bundled data for `category`; later dates are not covered.
    static func lastCoveredDate(for category: EclipseCategory) -> Date? {
        (category == .solar ? solarEclipses : lunarEclipses).map(\.date).max()
    }

    /// The last bundled eclipse of `category` when `yearsRange` years from `now` reach past it, else nil.
    static func dataEnd(for category: EclipseCategory, yearsRange: Int, now: Date) -> Date? {
        guard let last = lastCoveredDate(for: category),
              let endDate = AstroDateHelper.utcCalendar.date(byAdding: .year, value: yearsRange, to: now),
              endDate > last else { return nil }
        return last
    }

    // MARK: - Bounds Checking

    private static func isWithinBounds(lat: Double, lon: Double, bounds: EclipseBounds) -> Bool {
        let withinLat = lat >= bounds.latMin && lat <= bounds.latMax
        let withinLon: Bool
        if bounds.lonMin <= bounds.lonMax {
            withinLon = lon >= bounds.lonMin && lon <= bounds.lonMax
        } else {
            withinLon = lon >= bounds.lonMin || lon <= bounds.lonMax
        }
        return withinLat && withinLon
    }

    // MARK: - Duration Parsing

    private static func parseDurationToMinutes(_ duration: String) -> Double {
        func component(_ unit: String) -> Double {
            guard let range = duration.range(of: #"(\d+)\s*"# + unit, options: .regularExpression) else { return 0 }
            let digits = duration[range].prefix { $0.isNumber }
            return Double(digits) ?? 0
        }
        return component("h") * 60 + component("m") + component("s") / 60
    }

    // MARK: - Sao Miguel Override

    /// Override key: the eclipse instant in ISO 8601 with milliseconds ("2026-08-12T17:46:00.000Z").
    static func overrideKey(for eclipse: EclipseEvent) -> String {
        ISODate.stringWithMilliseconds(eclipse.date)
    }

    private static func getSaoMiguelPreciseOverride(_ eclipse: EclipseEvent, lat: Double, lon: Double) -> Double? {
        guard let overrides,
              isWithinBounds(lat: lat, lon: lon, bounds: overrides.location.bounds) else {
            return nil
        }

        let key = overrideKey(for: eclipse)
        switch eclipse.category {
        case .solar: return overrides.solar[key]
        case .lunar: return overrides.lunar[key]
        }
    }

    // MARK: - Local Lunar Visibility

    /// Percentage of 5-minute samples across the eclipse duration (centred on the peak)
    /// with the moon above the horizon.
    private static func getLocalLunarVisibility(_ eclipse: EclipseEvent, lat: Double, lon: Double) -> Double {
        let durationMinutes = max(parseDurationToMinutes(eclipse.duration), 1)
        let halfDuration = (durationMinutes * 60) / 2
        let eclipseTime = eclipse.date.timeIntervalSince1970
        let start = eclipseTime - halfDuration
        let end = eclipseTime + halfDuration
        let step: Double = 5 * 60

        var totalSamples = 0
        var visibleSamples = 0
        var t = start

        while t <= end {
            let moonPos = SunCalc.getMoonPosition(
                timeAndDate: Date(timeIntervalSince1970: t),
                latitude: lat,
                longitude: lon
            )
            totalSamples += 1
            if moonPos.altitude > 0 {
                visibleSamples += 1
            }
            t += step
        }

        guard totalSamples > 0 else { return 0 }
        return (Double(visibleSamples) / Double(totalSamples) * 100).rounded()
    }

    // MARK: - Public API

    /// Visibility percentage (0-100) for a location (ALGORITHM.md → "Eclipse Visibility").
    /// - Solar: Azores override, else the best matching region box (the share of the Sun covered).
    /// - Lunar: Azores override, else moon-altitude sampling (region boxes are not used): the share
    ///   of the eclipse during which the Moon is above the horizon.
    static func getVisibilityForLocation(_ eclipse: EclipseEvent, lat: Double, lon: Double) -> Double {
        if let override = getSaoMiguelPreciseOverride(eclipse, lat: lat, lon: lon) {
            return override
        }

        switch eclipse.category {
        case .solar:
            return bestRegion(eclipse, lat: lat, lon: lon)?.percentage ?? 0
        case .lunar:
            return getLocalLunarVisibility(eclipse, lat: lat, lon: lon)
        }
    }

    /// The matching solar region with the highest percentage.
    private static func bestRegion(_ eclipse: EclipseEvent, lat: Double, lon: Double) -> EclipseVisibility? {
        eclipse.visibility
            .filter { isWithinBounds(lat: lat, lon: lon, bounds: $0.bounds) }
            .max { $0.percentage < $1.percentage }
    }

    /// The eclipse type seen at a location. A total, annular or hybrid solar eclipse keeps its type
    /// only inside the central path: the best matching region is a path region ("Totality: …",
    /// "Annular path: …", "… annular at sunset") or, for a total eclipse, covers 100%. Elsewhere it
    /// is partial. A lunar eclipse looks the same wherever the Moon is up.
    static func localType(_ eclipse: EclipseEvent, lat: Double, lon: Double) -> EclipseType {
        guard eclipse.category == .solar, eclipse.type != .partial else { return eclipse.type }
        if let override = getSaoMiguelPreciseOverride(eclipse, lat: lat, lon: lon) {
            return eclipse.type == .total && override >= 100 ? .total : .partial
        }
        guard let region = bestRegion(eclipse, lat: lat, lon: lon) else { return .partial }
        let name = region.region.lowercased()
        let inPath = name.contains("totality") || name.contains("annular")
            || (eclipse.type == .total && region.percentage >= 100)
        return inPath ? eclipse.type : .partial
    }

    /// The local type is the central one only because the place is inside a path region. Those
    /// regions are bounding boxes, far wider than the path itself, so the place may still see a
    /// partial eclipse. The Azores override is exact.
    static func isRoughPathMatch(_ eclipse: EclipseEvent, lat: Double, lon: Double) -> Bool {
        guard eclipse.category == .solar, eclipse.type != .partial,
              getSaoMiguelPreciseOverride(eclipse, lat: lat, lon: lon) == nil else { return false }
        return localType(eclipse, lat: lat, lon: lon) == eclipse.type
    }

    /// A penumbral lunar eclipse with a magnitude below this is not noticeable to the eye.
    static let visiblePenumbralMagnitude = 0.6

    static func isTooFaintToSee(_ eclipse: EclipseEvent) -> Bool {
        eclipse.category == .lunar && eclipse.type == .penumbral && eclipse.magnitude < visiblePenumbralMagnitude
    }

    /// When an eclipse stops being listed: `date + duration / 2`. A solar eclipse's duration is the
    /// centre-line maximum for a total or annular eclipse, and its local maximum can come hours
    /// after the global one, so a solar eclipse stays at least 3 hours after greatest eclipse.
    static func listedUntil(_ eclipse: EclipseEvent) -> Date {
        var halfSpan = parseDurationToMinutes(eclipse.duration) * 60 / 2
        if eclipse.category == .solar { halfSpan = max(halfSpan, 3 * 3600) }
        return eclipse.date.addingTimeInterval(halfSpan)
    }

    /// Eclipses not yet over at `now` whose greatest eclipse is within `yearsRange` years.
    static func getUpcomingEclipses(lunarData: [EclipseEvent], solarData: [EclipseEvent], yearsRange: Int, now: Date = Date()) -> [EclipseEvent] {
        guard let endDate = AstroDateHelper.utcCalendar.date(byAdding: .year, value: yearsRange, to: now) else { return [] }

        return (lunarData + solarData)
            .filter { listedUntil($0) >= now && $0.date <= endDate }
            .sorted { $0.date < $1.date }
    }
}
