import Foundation

struct CometEvent: Identifiable {
    var id: String { designation }
    var name: String
    /// The JSON `id`. A comet with separate northern and southern windows has one entry for each.
    var designation: String
    var peakDate: Date
    var peakMagnitude: Double
    var hemisphere: String
    var description: String
    var viewingDirection: String?
    var viewingTime: String?
    var magnitudeRating: String
    var isActive: Bool
}
