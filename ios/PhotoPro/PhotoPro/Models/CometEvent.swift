import Foundation

struct CometEvent: Identifiable {
    var id: String { "\(name)-\(peakDate.timeIntervalSince1970)" }
    var name: String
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
