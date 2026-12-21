import Foundation

enum EclipseCalculator {
    // MARK: - JSON Data Loading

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

    // MARK: - Duration Parsing

    static func parseDurationToMinutes(_ duration: String) -> Double {
        func component(_ unit: String) -> Double {
            guard let range = duration.range(of: #"(\d+)\s*"# + unit, options: .regularExpression) else { return 0 }
            let digits = duration[range].prefix { $0.isNumber }
            return Double(digits) ?? 0
        }
        return component("h") * 60 + component("m") + component("s") / 60
    }

    // MARK: - Public API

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

    struct Observation: Identifiable {
        let eclipse: EclipseEvent
        let visibility: Double
        let local: SolarEclipse?
        let lunar: LunarEclipse?
        /// The best moment here, or greatest eclipse when nothing is visible here.
        var instant: Date { local?.peak ?? lunar?.peak ?? eclipse.date }
        var id: String { eclipse.id }
    }

    /// The local end can fall beyond the global three hour cutoff. Keep the
    /// entire visible interval even at the far end of the shadow track.
    static func upcoming(_ events: [EclipseEvent], yearsRange: Int, now: Date,
                         lat: Double, lon: Double, visibleOnly: Bool) -> [Observation] {
        guard let end = AstroDateHelper.utcCalendar.date(byAdding: .year, value: yearsRange, to: now) else { return [] }
        return events.compactMap { event -> Observation? in
            guard event.date <= end else { return nil }
            let cutoff = listedUntil(event)
            if let elements = event.elements {
                // Even the outer contacts fall within 3.5 hours of the table epoch.
                guard event.date.addingTimeInterval(4 * 3600) >= now else { return nil }
                let local = elements.circumstances(on: event.date, latitude: lat, longitude: lon)
                if visibleOnly {
                    guard let local, local.end >= now else { return nil }
                } else if max(cutoff, local?.end ?? cutoff) < now {
                    return nil
                }
                return Observation(eclipse: event, visibility: local?.coverage ?? 0, local: local, lunar: nil)
            }
            guard cutoff >= now else { return nil }
            let lunar = event.lunarCircumstances(latitude: lat, longitude: lon)
            guard !visibleOnly || lunar != nil else { return nil }
            return Observation(eclipse: event, visibility: lunar?.visibility ?? 0, local: nil, lunar: lunar)
        }.sorted { $0.instant < $1.instant }
    }
}
