import Foundation

/// What the user wants to be told about. No notification is sent until `isOn`, which asks iOS for permission.
struct AlertSettings: Codable, Equatable, Sendable {
    static let scoreRange = 50...95

    var isOn = false
    var goodLight = true
    /// Whether good light includes sunrises, announced the evening before.
    var sunrises = true
    var minimumScore = 80
    /// Whether good light counts for the place the app shows, besides the chosen saved places.
    var currentPlace = true
    var savedPlaceIDs: Set<String> = []
    var rareEvents = true
    var goldenHour = false
    /// The countdown on the Lock Screen. It is a Live Activity, not a notification, so it does not need `isOn`.
    var countdown = false
    var morningCountdown = false
}

/// Lenient, like the app's other stored data: a missing or unreadable value keeps its default.
extension AlertSettings {
    init(from decoder: Decoder) throws {
        let stored = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, or fallback: T) -> T {
            (try? stored.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        self.init()
        isOn = value(.isOn, or: isOn)
        goodLight = value(.goodLight, or: goodLight)
        sunrises = value(.sunrises, or: sunrises)
        minimumScore = min(Self.scoreRange.upperBound, max(Self.scoreRange.lowerBound, value(.minimumScore, or: minimumScore)))
        currentPlace = value(.currentPlace, or: currentPlace)
        savedPlaceIDs = value(.savedPlaceIDs, or: savedPlaceIDs)
        rareEvents = value(.rareEvents, or: rareEvents)
        goldenHour = value(.goldenHour, or: goldenHour)
        countdown = value(.countdown, or: countdown)
        morningCountdown = value(.morningCountdown, or: morningCountdown)
    }
}

/// Where a tap on an alert leads.
struct AlertTarget: Codable, Equatable, Sendable {
    enum Page: String, Codable, Sendable {
        /// The map at `time`, following the Sun or the Moon.
        case sun, moon
        /// The Night tab, for meteor showers.
        case night
    }

    var page: Page
    var time: Date
    /// The saved place the alert is about, or `nil` for the place the app shows.
    var savedPlaceID: String?
    /// The place the alert names, which can be gone or no longer shown. Alerts from earlier builds have none.
    var place: SavedLocation?
    /// A meteor evening can cross midnight elsewhere. This zone is for routing only.
    var eveningTimeZoneIdentifier: String?
}

struct PlannedAlert: Equatable, Sendable {
    let id: String
    let fireDate: Date
    let title: String
    let body: String
    let target: AlertTarget
}
