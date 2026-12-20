import Foundation
import Observation

/// An annual scan is shared by the dashboard and the Moon tab. The time of day
/// only changes which results remain, never which days need to be scanned.
struct OpportunityQuery: Hashable, Sendable {
    let start: Date
    let coordinateKey: String
    let zone: TimeZone

    @MainActor
    init(location: LocationStore, plan: PlanningStore) {
        self.init(day: plan.date(in: location.timeZone), coordinateKey: location.coordinateKey, zone: location.timeZone)
    }

    init(day: Date, coordinateKey: String, zone: TimeZone) {
        self.zone = zone
        self.coordinateKey = coordinateKey
        start = AstroDateHelper.localMidnight(for: day, in: zone)
    }
}

@MainActor
@Observable
final class OpportunityStore {
    nonisolated static let days = 365
    /// Live mode keeps an alignment in progress until this long after its later event.
    nonisolated static let grace: TimeInterval = 15 * 60
    /// A finished scan stands in for a later day that starts at most this many days after it.
    nonisolated static let standInDays = 7
    private var scans: [(query: OpportunityQuery, events: [ProximityEvent])] = []

    /// Alignments from `start`. A pinned day lists those that begin on or after `start`, and live
    /// mode keeps one until 15 minutes after its later event. Until the scan for a new local day
    /// finishes, a recent scan for the same place and time zone stands in if it began at most a week
    /// earlier. An older one would miss most of the year ahead and could wrongly look empty.
    func upcoming(for query: OpportunityQuery, from start: Date, live: Bool) -> [ProximityEvent]? {
        let scan = scans.first { $0.query == query } ?? scans.first { covers($0.query, query) }
        return scan?.events.filter { event in
            live ? max(event.sunTime, event.moonTime).addingTimeInterval(Self.grace) >= start
                 : min(event.sunTime, event.moonTime) >= start
        }
    }

    private func covers(_ scanned: OpportunityQuery, _ query: OpportunityQuery) -> Bool {
        scanned.coordinateKey == query.coordinateKey && scanned.zone == query.zone && scanned.start <= query.start
            && query.start <= AstroDateHelper.addDays(Self.standInDays, to: scanned.start, in: query.zone)
    }

    func load(_ query: OpportunityQuery, latitude: Double, longitude: Double) async {
        guard !scans.contains(where: { $0.query == query }) else { return }
        // Avoid starting 365 days of calculations for intermediate picker and pin positions.
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let events = await Self.scan(query, latitude: latitude, longitude: longitude)
        guard !Task.isCancelled else { return }
        scans.insert((query, events), at: 0)
        if scans.count > 4 { scans.removeLast() }
    }

    /// Starts a day early so that live mode still lists an alignment in progress across midnight.
    @concurrent
    private static func scan(_ query: OpportunityQuery, latitude: Double, longitude: Double) async -> [ProximityEvent] {
        let dayBefore = AstroDateHelper.addDays(-1, to: AstroDateHelper.localNoon(for: query.start, in: query.zone), in: query.zone)
        return ProximityFinder.findProximityEvents(startDate: dayBefore, days: days + 1, lat: latitude, lon: longitude, timeZone: query.zone)
            .sorted { min($0.sunTime, $0.moonTime) < min($1.sunTime, $1.moonTime) }
    }
}
