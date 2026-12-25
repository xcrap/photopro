import ActivityKit
import Foundation

/// One countdown on the Lock Screen (ALGORITHM.md → "Golden hour countdown"): it appears an hour before a
/// golden hour, counts to its start and then to its end.
struct GoldenHourCountdown: Equatable, Sendable {
    static let lead: TimeInterval = 3600
    /// iOS lets the app plan countdowns only while it is open, so it plans more than the next one.
    static let days = 3

    let attributes: GoldenHourAttributes
    let golden: GoldenHour

    var appears: Date { golden.start.addingTimeInterval(-Self.lead) }

    static func upcoming(at place: AlertPlace, mornings: Bool, format: TimeFormat, now: Date) -> [Self] {
        let today = AstroDateHelper.localNoon(for: now, in: place.timeZone)
        let attributes = GoldenHourAttributes(placeName: place.publicName, timeZoneIdentifier: place.timeZone.identifier, timeFormat: format)
        // Yesterday's can still run after midnight far north.
        return (-1..<days).flatMap { offset in
            GoldenHour.both(on: SunCalculator.getSunTimes(
                date: AstroDateHelper.addDays(offset, to: today, in: place.timeZone),
                lat: place.latitude, lon: place.longitude, timeZone: place.timeZone
            ))
        }
        .filter { $0.end > now && (mornings || !$0.isMorning) }
        .sorted { $0.start < $1.start }
        .map { Self(attributes: attributes, golden: $0) }
    }

    /// A small move of the GPS position shifts the times by a moment, which is no reason to start again.
    func isSame(as other: Self) -> Bool {
        attributes == other.attributes && golden.isMorning == other.golden.isMorning
            && abs(golden.start.timeIntervalSince(other.golden.start)) < 60
    }

    /// The same golden hour as seen from a place nearby, or under another name.
    func isNear(_ other: Self) -> Bool {
        golden.isMorning == other.golden.isMorning && abs(golden.start.timeIntervalSince(other.golden.start)) < 300
    }
}

/// iOS's Live Activities, as `AlertStore` needs them. The tests use one of their own.
@MainActor
protocol CountdownCenter {
    /// `false` when the user has turned Live Activities off for the app.
    var isAvailable: Bool { get }
    /// The countdowns on the Lock Screen and those waiting for their time.
    var planned: [GoldenHourCountdown] { get }
    /// Shows a countdown at its time, or at once when that has passed. Only works while the app is open.
    func plan(_ countdown: GoldenHourCountdown, now: Date) -> Bool
    /// Has a running countdown drawn once more when its golden hour ends.
    func followToEnd(_ countdown: GoldenHourCountdown) async
    func remove(_ countdown: GoldenHourCountdown) async
}

struct SystemCountdownCenter: CountdownCenter {
    private typealias CountdownActivity = Activity<GoldenHourAttributes>

    var isAvailable: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    var planned: [GoldenHourCountdown] { Self.activities.map(Self.countdown) }

    nonisolated private static var activities: [CountdownActivity] {
        CountdownActivity.activities.filter { $0.activityState != .ended && $0.activityState != .dismissed }
    }

    nonisolated private static func countdown(_ activity: CountdownActivity) -> GoldenHourCountdown {
        GoldenHourCountdown(attributes: activity.attributes, golden: activity.content.state.golden)
    }

    /// Without a server, iOS draws a running countdown again only when its content goes stale: at the
    /// start of the golden hour, or at the end once it has started.
    nonisolated private static func content(_ countdown: GoldenHourCountdown, started: Bool) -> ActivityContent<GoldenHourAttributes.ContentState> {
        ActivityContent(
            state: .init(appears: countdown.appears, golden: countdown.golden),
            staleDate: started ? countdown.golden.end : countdown.golden.start
        )
    }

    func plan(_ countdown: GoldenHourCountdown, now: Date) -> Bool {
        let content = Self.content(countdown, started: countdown.golden.start <= now)
        do {
            if countdown.appears <= now {
                _ = try CountdownActivity.request(attributes: countdown.attributes, content: content)
            } else {
                let start = Formatting.formatTime(countdown.golden.start, format: countdown.attributes.timeFormat, timeZone: countdown.attributes.timeZone)
                _ = try CountdownActivity.request(
                    attributes: countdown.attributes, content: content, style: .standard,
                    alertConfiguration: AlertConfiguration(
                        title: "\(countdown.golden.title) in 1 hour", body: "It starts at \(start) in \(countdown.attributes.placeName).", sound: .default
                    ),
                    start: countdown.appears
                )
            }
            return true
        } catch {
            return false
        }
    }

    // Off the main actor, because an `Activity` cannot be handed over to another one.
    @concurrent
    func followToEnd(_ countdown: GoldenHourCountdown) async {
        for activity in Self.activities where Self.countdown(activity) == countdown && activity.content.staleDate != countdown.golden.end {
            await activity.update(Self.content(countdown, started: true))
        }
    }

    @concurrent
    func remove(_ countdown: GoldenHourCountdown) async {
        for activity in Self.activities where Self.countdown(activity) == countdown {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
