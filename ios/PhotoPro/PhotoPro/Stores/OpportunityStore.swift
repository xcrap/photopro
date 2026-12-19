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
        zone = location.timeZone
        coordinateKey = location.coordinateKey
        start = AstroDateHelper.localMidnight(for: plan.date(in: zone), in: zone)
    }
}

@MainActor
@Observable
final class OpportunityStore {
    private var scans: [(query: OpportunityQuery, events: [ProximityEvent])] = []

    func upcoming(for query: OpportunityQuery, from start: Date) -> [ProximityEvent]? {
        scans.first { $0.query == query }?.events.filter { min($0.sunTime, $0.moonTime) >= start }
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

    @concurrent
    private static func scan(_ query: OpportunityQuery, latitude: Double, longitude: Double) async -> [ProximityEvent] {
        ProximityFinder.findProximityEvents(startDate: query.start, days: 365, lat: latitude, lon: longitude, timeZone: query.zone)
            .sorted { min($0.sunTime, $0.moonTime) < min($1.sunTime, $1.moonTime) }
    }
}
