import Foundation

enum ProximityType: String, Codable, Sendable {
    case moonriseSunrise = "moonrise-sunrise"
    case moonriseSunset = "moonrise-sunset"
    case moonsetSunrise = "moonset-sunrise"
    case moonsetSunset = "moonset-sunset"

    var label: String {
        switch self {
        case .moonriseSunrise: return "Moonrise + Sunrise"
        case .moonriseSunset: return "Moonrise + Sunset"
        case .moonsetSunrise: return "Moonset + Sunrise"
        case .moonsetSunset: return "Moonset + Sunset"
        }
    }

    var moonLabel: String {
        switch self {
        case .moonriseSunrise, .moonriseSunset: return "Moonrise"
        case .moonsetSunrise, .moonsetSunset: return "Moonset"
        }
    }

    var sunLabel: String {
        switch self {
        case .moonriseSunrise, .moonsetSunrise: return "Sunrise"
        case .moonriseSunset, .moonsetSunset: return "Sunset"
        }
    }

    var sunProfile: WeatherProfile {
        switch self {
        case .moonriseSunrise, .moonsetSunrise: return .sunrise
        case .moonriseSunset, .moonsetSunset: return .sunset
        }
    }

    /// Cross pairs (moonrise+sunset, moonset+sunrise): the moon is opposite the Sun.
    var isCrossPair: Bool {
        switch self {
        case .moonriseSunset, .moonsetSunrise: return true
        case .moonriseSunrise, .moonsetSunset: return false
        }
    }
}

enum ProximityQuality: Sendable {
    case excellent
    case good
    case fair

    var label: String {
        switch self {
        case .excellent: return "Excellent"
        case .good: return "Good"
        case .fair: return "Fair"
        }
    }
}

struct ProximityEvent: Identifiable, Sendable {
    /// The two instants identify a pair: with pairs across midnight, one local day can hold two of the same type.
    var id: String { "\(type.rawValue)-\(moonTime.timeIntervalSince1970)-\(sunTime.timeIntervalSince1970)" }
    /// Local midnight of the day of the pair's earlier event (location time zone).
    var date: Date
    var type: ProximityType
    var timeDiffMinutes: Double
    /// Azimuth deviation (from the Sun for same-event pairs, from the anti-solar point for cross pairs).
    var azimuthDiff: Double
    var moonIllumination: Double
    var description: String
    var moonTime: Date
    var sunTime: Date

    var quality: ProximityQuality {
        if azimuthDiff <= 5 && timeDiffMinutes <= 10 { return .excellent }
        if azimuthDiff <= 10 && timeDiffMinutes <= 20 { return .good }
        return .fair
    }

    /// Astronomy-only score (0–100).
    var astronomyScore: Int {
        let azScore = max(0, min(100, 100 - (azimuthDiff / 30) * 100))
        let timeScore = max(0, min(100, 100 - (timeDiffMinutes / 30) * 100))
        return Int((azScore * 0.6 + timeScore * 0.4).rounded())
    }

    var alignmentDescription: String {
        let angle = Formatting.formatDegrees(azimuthDiff)
        return type.isCrossPair ? "\(angle) from opposite" : "\(angle) apart"
    }

    func combinedScore(weather: Int?) -> Int? {
        guard let weather else { return nil }
        return Int((Double(astronomyScore + weather) / 2).rounded())
    }

    var timingDescription: String {
        let minutes = Int(timeDiffMinutes.rounded())
        let sun = type.sunLabel.lowercased()
        guard minutes > 0 else { return "\(type.moonLabel) within a minute of \(sun)" }
        let relation = moonTime < sunTime ? "before" : "after"
        return "\(type.moonLabel) \(minutes) min \(relation) \(sun)"
    }
}
