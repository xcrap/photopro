import Foundation

enum EclipseType: String, Codable, Sendable {
    case total
    case partial
    case annular
    case penumbral
    case hybrid
}

enum EclipseCategory: String, Codable, Sendable {
    case solar
    case lunar
}

struct EclipseEvent: Identifiable, Decodable, Sendable {
    var id: String { "\(dateString)-\(category.rawValue)" }
    /// Peak instant (parsed once from `dateString`).
    var date: Date
    var dateString: String
    var type: EclipseType
    var category: EclipseCategory
    var duration: String
    /// Lunar only, from NASA's catalogue: minutes from the first to the last partial phase, totality
    /// included, and minutes of totality. Nil for a phase this eclipse does not have.
    var partialMinutes: Double?
    var totalMinutes: Double?
    var magnitude: Double
    var elements: BesselianElements?
    var description: String
    /// Legacy UTC display string from the JSON; the UI formats `date` in the location time zone instead.
    var peakTime: String?

    enum CodingKeys: String, CodingKey {
        case dateString = "date"
        case type, category, duration, partialMinutes, totalMinutes, magnitude, elements, description, peakTime
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dateString = try c.decode(String.self, forKey: .dateString)
        guard let parsed = ISODate.parse(dateString) else {
            throw DecodingError.dataCorruptedError(forKey: .dateString, in: c, debugDescription: "Invalid ISO 8601 date \(dateString)")
        }
        date = parsed
        type = try c.decode(EclipseType.self, forKey: .type)
        category = try c.decode(EclipseCategory.self, forKey: .category)
        duration = try c.decodeIfPresent(String.self, forKey: .duration) ?? ""
        if category == .lunar {
            if type != .penumbral { partialMinutes = try c.decode(Double.self, forKey: .partialMinutes) }
            if type == .total { totalMinutes = try c.decode(Double.self, forKey: .totalMinutes) }
        }
        magnitude = try c.decodeIfPresent(Double.self, forKey: .magnitude) ?? 0
        elements = category == .solar ? try c.decode(BesselianElements.self, forKey: .elements) : nil
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        peakTime = try c.decodeIfPresent(String.self, forKey: .peakTime)
    }
}

/// Decodes an array element-by-element, dropping entries that fail instead of failing the whole file.
/// A dropped entry is reported (logged, and an assertion failure in DEBUG builds).
struct LossyDecodable<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        do {
            value = try T(from: decoder)
        } catch {
            BundledData.report("Dropped \(T.self) at \(decoder.codingPath.map(\.stringValue)): \(error)")
            value = nil
        }
    }
}
