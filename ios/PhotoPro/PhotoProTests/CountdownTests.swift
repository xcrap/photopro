import Foundation
import Testing
@testable import PhotoPro

/// Stands in for iOS's Live Activities.
@MainActor
private final class FakeCountdownCenter: CountdownCenter {
    var isAvailable = true
    var accepts = true
    private(set) var planned: [GoldenHourCountdown] = []
    private(set) var followed: [GoldenHourCountdown] = []
    private(set) var requests = 0

    func plan(_ countdown: GoldenHourCountdown, now: Date) -> Bool {
        guard accepts else { return false }
        requests += 1
        planned.append(countdown)
        return true
    }
    func followToEnd(_ countdown: GoldenHourCountdown) async { followed.append(countdown) }
    func remove(_ countdown: GoldenHourCountdown) async { planned.removeAll { $0 == countdown } }
}

@MainActor
struct CountdownTests {
    private let zone = TimeZone(identifier: "America/New_York")!
    /// 09:00 in New York: the morning golden hour is over and the evening one starts at about 15:50.
    private let morning = ISODate.parse("2026-12-22T14:00:00Z")!
    private let newYork = SavedLocation(id: "current", name: "New York", latitude: 40.713, longitude: -74.006, timeZoneIdentifier: "America/New_York")

    private func context(_ place: SavedLocation?) -> AlertStore.Context {
        .init(current: place, saved: [], timeFormat: .twentyFourHour)
    }

    private func withStore(_ body: @MainActor (AlertStore, FakeCountdownCenter) async throws -> Void) async throws {
        let suite = "CountdownTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = FakeCountdownCenter()
        try await body(AlertStore(defaults: defaults, countdowns: center) { _, _ in throw CancellationError() }, center)
    }

    private func upcoming(_ place: SavedLocation, mornings: Bool = false, now: Date) -> [GoldenHourCountdown] {
        GoldenHourCountdown.upcoming(
            at: AlertPlace(name: place.name, latitude: place.latitude, longitude: place.longitude, timeZoneIdentifier: place.timeZoneIdentifier),
            mornings: mornings, format: .twentyFourHour, now: now
        )
    }

    @Test func theComingEveningsArePlannedAndMorningsOnRequest() throws {
        let evenings = upcoming(newYork, now: morning)
        #expect(evenings.count == 3)
        #expect(evenings.allSatisfy { !$0.golden.isMorning })
        let sun = SunCalculator.getSunTimes(date: morning, lat: newYork.latitude, lon: newYork.longitude, timeZone: zone)
        let first = try #require(evenings.first)
        #expect(first.golden.start == sun.goldenHourStart)
        #expect(first.golden.end == sun.goldenHourEnd)
        #expect(first.golden.crossing == sun.sunset)
        #expect(first.appears == sun.goldenHourStart?.addingTimeInterval(-3600))

        let all = upcoming(newYork, mornings: true, now: morning)
        // Today's morning one is over.
        #expect(all.map(\.golden.isMorning) == [false, true, false, true, false])
        #expect(all.map(\.golden.start) == all.map(\.golden.start).sorted())
        // One that is running still counts, until its end.
        #expect(upcoming(newYork, now: first.golden.start.addingTimeInterval(60)).first == first)
        #expect(upcoming(newYork, now: first.golden.end).first != first)
        // Tromsø has no golden hour with both ends in December.
        let tromso = SavedLocation(id: "t", name: "Tromsø", latitude: 69.65, longitude: 18.96, timeZoneIdentifier: "Europe/Oslo")
        #expect(upcoming(tromso, mornings: true, now: morning).isEmpty)
    }

    @Test func nothingIsPlannedUntilItIsOnAndOffTakesItAway() async throws {
        try await withStore { store, center in
            await store.refreshCountdown(context(newYork), now: morning)
            #expect(center.requests == 0)
            store.update { $0.countdown = true }
            // Notifications are off, and the countdown does not need them.
            #expect(!store.isActive)
            await store.refreshCountdown(context(newYork), now: morning)
            #expect(center.planned.count == 3)
            await store.refreshCountdown(context(newYork), now: morning.addingTimeInterval(600))
            #expect(center.requests == 3)
            store.update { $0.countdown = false }
            await store.refreshCountdown(context(newYork), now: morning)
            #expect(center.planned.isEmpty)
        }
    }

    @Test func aSwipedCountdownStaysAwayAndTheNextOneIsPlanned() async throws {
        try await withStore { store, center in
            store.update { $0.countdown = true }
            await store.refreshCountdown(context(newYork), now: morning)
            let first = try #require(center.planned.first)
            await center.remove(first)
            let running = first.appears.addingTimeInterval(300)
            await store.refreshCountdown(context(newYork), now: running)
            #expect(!center.planned.contains { $0.isSame(as: first) })
            // Turning it off and on again asks for it.
            store.update { $0.countdown = false }
            await store.refreshCountdown(context(newYork), now: running)
            store.update { $0.countdown = true }
            await store.refreshCountdown(context(newYork), now: running)
            #expect(center.planned.contains { $0.isSame(as: first) })
        }
    }

    @Test func aRunningCountdownIsFollowedToItsEndAndThenRemoved() async throws {
        try await withStore { store, center in
            store.update { $0.countdown = true }
            await store.refreshCountdown(context(newYork), now: morning)
            let first = try #require(center.planned.first)
            #expect(store.nextCountdownEnd == first.golden.end)
            await store.refreshCountdown(context(newYork), inBackground: true, now: first.golden.start.addingTimeInterval(1))
            #expect(center.followed == [first])
            await store.refreshCountdown(context(newYork), inBackground: true, now: first.golden.end)
            #expect(!center.planned.contains(first))
            // iOS does not take new ones in the background.
            #expect(center.requests == 3)
        }
    }

    @Test func anotherPlaceReplacesThemButAGPSJitterDoesNot() async throws {
        try await withStore { store, center in
            store.update { $0.countdown = true }
            await store.refreshCountdown(context(newYork), now: morning)
            var moved = newYork
            moved.longitude -= 0.001
            await store.refreshCountdown(context(moved), now: morning)
            #expect(center.requests == 3)
            // Until the new place's time zone is known, nothing changes.
            await store.refreshCountdown(context(nil), now: morning)
            #expect(center.planned.count == 3)
            let azores = SavedLocation(id: "a", name: "Ponta Delgada", latitude: 37.741, longitude: -25.67, timeZoneIdentifier: "Atlantic/Azores")
            await store.refreshCountdown(context(azores), now: morning)
            #expect(center.planned.count == 3)
            #expect(center.planned.allSatisfy { $0.attributes.placeName == "Ponta Delgada" })
        }
    }

    @Test func aRefusedCountdownIsTriedAgain() async throws {
        try await withStore { store, center in
            store.update { $0.countdown = true }
            center.accepts = false
            center.isAvailable = false
            await store.refreshCountdown(context(newYork), now: morning)
            #expect(!store.isCountdownAllowed)
            center.accepts = true
            center.isAvailable = true
            await store.refreshCountdown(context(newYork), now: morning)
            #expect(store.isCountdownAllowed)
            #expect(center.planned.count == 3)
        }
    }
}
