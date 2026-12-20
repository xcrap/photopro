import Foundation
import os

/// Loads the bundled JSON files in `Data/` (eclipses, meteor showers, comets).
///
/// A missing or malformed file, or an element that fails to decode, is logged as an error and
/// stops a DEBUG build. A release build keeps the elements that decode.
enum BundledData {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PhotoPro", category: "BundledData")

    /// `resource.json` from the main bundle, or nil (reported) when it is missing or malformed.
    static func load<T: Decodable>(_ resource: String, as type: T.Type) -> T? {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "json") else {
            report("Missing bundled file \(resource).json")
            return nil
        }
        do {
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
        } catch {
            report("Could not decode \(resource).json: \(error)")
            return nil
        }
    }

    /// A bundled JSON array decoded element by element. Elements that fail are dropped and reported.
    static func loadArray<Element: Decodable>(_ resource: String, of type: Element.Type) -> [Element] {
        (load(resource, as: [LossyDecodable<Element>].self) ?? []).compactMap(\.value)
    }

    static func report(_ message: String) {
        logger.error("\(message, privacy: .public)")
        assertionFailure(message)
    }
}
