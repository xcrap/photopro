import Foundation
import SwiftUI
import Testing
@testable import PhotoPro

/// Stands in for iOS's Live Activities.
@MainActor
private final class FakeCountdownCenter: CountdownCenter {
    var isAvailable = true
    var accepts = true
    /// How many iOS allows at once.
    var limit = Int.max
    private(set) var planned: [GoldenHourCountdown] = []
    private(set) var followed: [GoldenHourCountdown] = []
    private(set) var requests = 0
    var beforeRemoval: (@MainActor () async -> Void)?

    func plan(_ countdown: GoldenHourCountdown, now: Date) -> Bool {
        guard accepts, planned.count < limit else { return false }
        requests += 1
        planned.append(countdown)
        return true
    }
    func followToEnd(_ countdown: GoldenHourCountdown) async { followed.append(countdown) }
    func remove(_ countdown: GoldenHourCountdown) async {
        let pause = beforeRemoval
        beforeRemoval = nil
        await pause?()
        planned.removeAll { $0 == countdown }
    }
}

@MainActor
struct CountdownTests {
    private let zone = TimeZone(identifier: "America/New_York")!
    /// 09:00 in New York: the morning golden hour is over and the evening one starts at about 15:50.
    private let morning = ISODate.parse("2026-12-22T14:00:00Z")!
    private let newYork = SavedLocation(id: "current", name: "New York", latitude: 40.713, longitude: -74.006, timeZoneIdentifier: "America/New_York")

    private func context(_ place: SavedLocation?, isNaming: Bool = false) -> AlertStore.Context {
        .init(current: place, saved: [], timeFormat: .twentyFourHour, isNaming: isNaming)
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

    @Test func anOldCoordinateLabelIsNeverPublishedInActivityAttributes() throws {
        var pin = newYork
        pin.name = "40.7130°, −74.0060°"
        let first = try #require(upcoming(pin, now: morning).first)
        #expect(first.attributes.placeName == "Selected location")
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

    @Test func turningOffDuringAMoveStopsTheOldCountdownPlan() async throws {
        try await withStore { store, center in
            store.update { $0.countdown = true }
            await store.refreshCountdown(context(newYork), now: morning)
            let azores = SavedLocation(id: "a", name: "Ponta Delgada", latitude: 37.741, longitude: -25.67, timeZoneIdentifier: "Atlantic/Azores")
            let (removals, signal) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
            center.beforeRemoval = {
                await withCheckedContinuation { pending in signal.yield(pending) }
            }
            let move = Task {
                await store.refreshCountdown(context(azores), now: morning)
                signal.finish()
            }
            var iterator = removals.makeAsyncIterator()
            let pending = try #require(await iterator.next())
            store.update { $0.countdown = false }
            // Resume the in-flight removal only once the newer refresh yields the main actor.
            Task { @MainActor in pending.resume() }
            await store.refreshCountdown(context(azores), now: morning)
            await move.value
            #expect(center.requests == 3)
            #expect(center.planned.isEmpty)
        }
    }

    @Test func anInterruptedMovePreservesDismissalsOfRetainedCountdowns() async throws {
        try await withStore { store, center in
            store.update { $0.countdown = true }
            await store.refreshCountdown(context(newYork), now: morning)
            let azores = SavedLocation(id: "a", name: "Ponta Delgada", latitude: 37.741, longitude: -25.67, timeZoneIdentifier: "Atlantic/Azores")
            // Return to New York while iOS is ending the first of three activities.
            center.beforeRemoval = { withUnsafeCurrentTask { $0?.cancel() } }
            await store.refreshCountdown(context(azores), now: morning)
            #expect(center.planned.count == 2)
            let retained = try #require(center.planned.first)
            await store.refreshCountdown(context(newYork), now: morning)
            #expect(center.planned.count == 3)

            // Swipe away one that never needed to be replaced, after it appears.
            await center.remove(retained)
            await store.refreshCountdown(context(newYork), now: retained.appears.addingTimeInterval(60))
            #expect(!center.planned.contains { $0.isSame(as: retained) })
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

    @Test func aRunningCountdownComesBackWithItsPlace() async throws {
        try await withStore { store, center in
            store.update { $0.countdown = true }
            await store.refreshCountdown(context(newYork), now: morning)
            let first = try #require(center.planned.first)
            let running = first.appears.addingTimeInterval(300)
            // A look at a place far away, left at once so that the app is already in the background.
            let azores = SavedLocation(id: "a", name: "Ponta Delgada", latitude: 37.741, longitude: -25.67, timeZoneIdentifier: "Atlantic/Azores")
            await store.refreshCountdown(context(azores), inBackground: true, now: running)
            #expect(center.planned.isEmpty)
            await store.refreshCountdown(context(newYork), now: running)
            #expect(center.planned.contains { $0.isSame(as: first) })
            // A place nearby, where golden hour starts within the same minute, takes over the running one.
            var hoboken = newYork
            hoboken.name = "Hoboken"
            hoboken.longitude -= 0.02
            await store.refreshCountdown(context(hoboken), now: running)
            #expect(center.planned.count == 3)
            #expect(center.planned.allSatisfy { $0.attributes.placeName == "Hoboken" })
            // Swiped away, it stays away also after a look at another place.
            await center.remove(try #require(center.planned.min { $0.golden.start < $1.golden.start }))
            await store.refreshCountdown(context(azores), now: running)
            await store.refreshCountdown(context(hoboken), now: running)
            #expect(center.planned.allSatisfy { $0.appears > running })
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

    /// After a short move the new spot has no name for a second or two, and the user may lock the iPhone
    /// before it does: iOS then lets the app remove countdowns but plan none.
    @Test func aShortMoveNeverLosesTheCountdown() async throws {
        var unnamed = newYork
        unnamed.latitude += 0.05
        unnamed.name = "40.7630°, −74.0060°"
        var yonkers = unnamed
        yonkers.name = "Yonkers"
        try await withStore { store, center in
            store.update { $0.countdown = true }
            await store.refreshCountdown(context(newYork), now: morning)
            await store.refreshCountdown(context(unnamed, isNaming: true), now: morning)
            #expect(center.requests == 3)
            #expect(center.planned.allSatisfy { $0.attributes.placeName == "New York" })
            await store.refreshCountdown(context(yonkers), inBackground: true, now: morning)
            #expect(center.planned.count == 3)

            // Locked while they were being replaced: iOS refuses the new ones.
            center.accepts = false
            let locked = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                await store.refreshCountdown(context(yonkers), now: morning)
            }
            await locked.value
            #expect(center.planned.map(\.attributes.placeName) == ["New York", "New York", "New York"])

            // Back in the app the new name takes over, also with no room for one more.
            center.accepts = true
            center.limit = 3
            await store.refreshCountdown(context(yonkers), now: morning)
            #expect(center.planned.map(\.attributes.placeName) == ["Yonkers", "Yonkers", "Yonkers"])
            // In the background one that is over still goes.
            let end = try #require(center.planned.map(\.golden.end).min())
            await store.refreshCountdown(context(yonkers), inBackground: true, now: end)
            #expect(center.planned.count == 2)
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

/// Leaves iOS's notifications alone.
private struct NoAlertCenter: AlertCenter {
    func isAllowed() async -> Bool? { nil }
    func askPermission() async -> Bool { false }
    func schedule(_ alerts: [PlannedAlert], preserving events: PendingEvents?) async -> Set<String> { [] }
}

/// A saved forecast gives a new place its time zone in the same frame, as `WeatherSync` does.
private struct SameFrameZone: ViewModifier {
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings

    func body(content: Content) -> some View {
        content
            .onChange(of: location.coordinateKey) { settings.timeFormat = .twelveHour }
            .onChange(of: settings.timeFormat) {
                location.applyForecastTimeZone("America/Chicago", latitude: location.latitude, longitude: location.longitude)
            }
    }
}

@MainActor
struct AlertSyncTests {
    /// SwiftUI leaves out changes that follow each other in one frame.
    @Test func aPlaceWhoseZoneArrivesInTheSameFrameIsPlanned() async throws {
        let suite = "AlertSyncTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let location = LocationStore(defaults: defaults, usesGPS: false) { _, _ in nil }
        location.setLocation(lat: 40.713, lon: -74.006, name: "New York", timeZoneIdentifier: "America/New_York")
        let settings = SettingsStore(defaults: defaults)
        settings.timeFormat = .twentyFourHour
        let center = FakeCountdownCenter()
        let alerts = AlertStore(defaults: defaults, center: NoAlertCenter(), countdowns: center) { _, _ in throw CancellationError() }
        alerts.update { $0.countdown = true }
        let weather = WeatherStore(latitude: location.latitude, longitude: location.longitude, timeZone: location.timeZone, defaults: defaults)

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: Color.clear
                .modifier(SameFrameZone())
                .modifier(AlertSync(widgetData: nil))
                .environment(location).environment(settings).environment(weather).environment(alerts)
                .environment(\.scenePhase, .active)
        )
        window.isHidden = false
        defer { window.isHidden = true }

        func isPlanned(_ name: String) async throws -> Bool {
            for _ in 0..<100 where !center.planned.contains(where: { $0.attributes.placeName == name }) {
                try await Task.sleep(for: .milliseconds(50))
            }
            return center.planned.contains { $0.attributes.placeName == name }
        }
        #expect(try await isPlanned("New York"))
        location.setLocation(lat: 39.1, lon: -94.579, name: "Kansas City")
        #expect(try await isPlanned("Kansas City"))
    }
}
