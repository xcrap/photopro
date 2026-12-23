import ActivityKit
import Foundation

/// What the golden hour countdown on the Lock Screen and in the Dynamic Island shows. It is all known in
/// advance, so nothing has to be sent while it runs.
struct GoldenHourAttributes: ActivityAttributes, Equatable {
    struct ContentState: Codable, Hashable {
        /// When the countdown appears, where its bar starts.
        var appears: Date
        var golden: GoldenHour
    }

    var placeName: String
    var timeZoneIdentifier: String
    var timeFormat: TimeFormat

    var timeZone: TimeZone { TimeZone(identifier: timeZoneIdentifier) ?? .current }
}
