import Foundation

/// Only the active numbers travel to the widget. Names and the preset library stay in the app.
struct ScoringRules: Equatable, Codable, Sendable {
    static let standard = ScoringRules()

    var sunrise = ScoreRule.sun
    var sunset = ScoreRule.sun
    var night = ScoreRule.night
    var clearSky = ScoreRule.clearSky
    var nightHours = 3
    var sunsetUsesSunrise = false

    /// Editors and validation always see the stored rules. Scoring follows the link without
    /// overwriting sunset preferences, so they can be restored by turning the link off.
    func effectiveRule(for profile: WeatherProfile) -> ScoreRule {
        profile == .sunset && sunsetUsesSunrise ? sunrise : self[profile]
    }

    subscript(profile: WeatherProfile) -> ScoreRule {
        get {
            switch profile {
            case .sunrise: sunrise
            case .sunset: sunset
            case .night: night
            case .clearSky: clearSky
            }
        }
        set {
            switch profile {
            case .sunrise: sunrise = newValue
            case .sunset: sunset = newValue
            case .night: night = newValue
            case .clearSky: clearSky = newValue
            }
        }
    }

    var isValid: Bool {
        (1...6).contains(nightHours) && WeatherProfile.allCases.allSatisfy { self[$0].isValid(for: $0) }
    }
}

extension ScoringRules {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sunrise = try values.decode(ScoreRule.self, forKey: .sunrise)
        sunset = try values.decode(ScoreRule.self, forKey: .sunset)
        night = try values.decode(ScoreRule.self, forKey: .night)
        clearSky = try values.decode(ScoreRule.self, forKey: .clearSky)
        nightHours = try values.decode(Int.self, forKey: .nightHours)
        sunsetUsesSunrise = try values.decodeIfPresent(Bool.self, forKey: .sunsetUsesSunrise) ?? false
    }
}

enum ScoreFactor: String, Codable, CodingKeyRepresentable, CaseIterable, Sendable {
    case lowerClouds, highClouds, clearSky, layers, wind, humidity, darkness

    var label: String {
        switch self {
        case .lowerClouds: "Low and mid cloud"
        case .highClouds: "High clouds"
        case .clearSky: "Clear sky"
        case .layers: "All layers clear"
        case .wind: "Wind"
        case .humidity: "Humidity"
        case .darkness: "Moon darkness"
        }
    }
}

struct ScoreRule: Equatable, Codable, Sendable {
    static let sun = ScoreRule(weights: [.lowerClouds: 60, .highClouds: 30, .wind: 10], idealWind: 10, maxWind: 40)
    static let night = ScoreRule(weights: [.clearSky: 40, .wind: 30, .humidity: 15, .darkness: 15],
                                 idealWind: 8, maxWind: 12, limitClouds: true, limitMoon: true)
    static let clearSky = ScoreRule(weights: [.clearSky: 50, .layers: 20, .wind: 20, .humidity: 10],
                                    idealWind: 8, maxWind: 12, limitClouds: true)

    private(set) var weights: [ScoreFactor: Int]
    var idealWind: Int
    var maxWind: Int
    var idealHighCloud = 55
    /// Percentage of the score lost per mm, up to 2.5 mm.
    var rainPenalty = 32
    var limitClouds = false
    var limitMoon = false

    var factors: [ScoreFactor] { ScoreFactor.allCases.filter { weights[$0] != nil } }

    func isValid(for profile: WeatherProfile) -> Bool {
        weights.keys == ScoringRules.standard[profile].weights.keys &&
        weights.values.allSatisfy { (0...100).contains($0) } && weights.values.reduce(0, +) == 100 &&
        (0...99).contains(idealWind) && (1...100).contains(maxWind) && idealWind < maxWind &&
        (0...100).contains(idealHighCloud) && (0...40).contains(rainPenalty)
    }

    func share(_ factor: ScoreFactor) -> Double { Double(weights[factor] ?? 0) / 100 }

    /// Keep a slider at the requested percentage. Divide the rest in the proportions from when
    /// the drag began. Round the running total so that the last point always has a home.
    func setting(_ factor: ScoreFactor, to value: Int) -> Self {
        guard let old = weights[factor] else { return self }
        var result = self
        let target = min(100, max(0, value))
        result.weights[factor] = target
        let others = factors.filter { $0 != factor }
        let total = old == 100 ? others.count : 100 - old
        var accumulated = 0, assigned = 0
        for other in others {
            accumulated += old == 100 ? 1 : weights[other, default: 0]
            let points = ((100 - target) * accumulated + total / 2) / total
            result.weights[other] = points - assigned
            assigned = points
        }
        return result
    }
}
