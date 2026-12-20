import Foundation
import MapKit
import Observation

/// A place picked from search: name, coordinate and (when MapKit knows it) IANA time zone.
struct PlaceResult: Sendable, Equatable {
    var name: String
    var subtitle: String
    var latitude: Double
    var longitude: Double
    var timeZoneIdentifier: String?
}

/// Place search with `MKLocalSearchCompleter` suggestions, resolved with `MKLocalSearch`.
@MainActor
@Observable
final class PlaceSearchModel: NSObject {
    struct Suggestion: Identifiable {
        let id: Int
        let title: String
        let subtitle: String
        fileprivate let completion: MKLocalSearchCompletion
    }

    var query = "" {
        didSet { updateQuery() }
    }
    private(set) var suggestions: [Suggestion] = []
    private(set) var isSearching = false
    private(set) var errorMessage: String?
    /// MapKit answered the current text with no places.
    private(set) var foundNothing = false

    /// Prefer places in this region, such as the visible map.
    @ObservationIgnored var region: MKCoordinateRegion? {
        didSet {
            if let region { completer?.region = region }
        }
    }

    /// Created by the first query, so a screen that never searches allocates no completer.
    @ObservationIgnored private var completer: MKLocalSearchCompleter?

    private func updateQuery() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        errorMessage = nil
        foundNothing = false
        if trimmed.isEmpty {
            completer?.cancel()
            suggestions = []
        } else {
            activeCompleter().queryFragment = trimmed
        }
    }

    private func activeCompleter() -> MKLocalSearchCompleter {
        if let completer { return completer }
        let completer = MKLocalSearchCompleter()
        completer.resultTypes = [.address, .pointOfInterest]
        if let region { completer.region = region }
        completer.delegate = self
        self.completer = completer
        return completer
    }

    fileprivate func receive(_ results: [MKLocalSearchCompletion]) {
        suggestions = results.prefix(8).enumerated().map { index, completion in
            Suggestion(id: index, title: completion.title, subtitle: completion.subtitle, completion: completion)
        }
        foundNothing = results.isEmpty
    }

    /// Drop the previous text's suggestions, so they never sit beside an error.
    fileprivate func fail(_ error: Error) {
        suggestions = []
        // MapKit reports a text with no matches as an error, not as an empty list.
        if let code = (error as? MKError)?.code, code == .placemarkNotFound || code == .directionsNotFound {
            foundNothing = true
        } else {
            errorMessage = Self.message(for: error)
        }
    }

    /// Plain text instead of MapKit's "MKErrorDomain error 3".
    static func message(for error: Error) -> String {
        switch (error as? MKError)?.code {
        case .loadingThrottled:
            "Too many searches. Wait a moment and try again."
        case .placemarkNotFound:
            "Couldn't find that place."
        default:
            "Search isn't available. Check your connection and try again."
        }
    }

    /// Resolve a suggestion to a coordinate and time zone.
    func resolve(_ suggestion: Suggestion) async -> PlaceResult? {
        isSearching = true
        defer { isSearching = false }
        let search = MKLocalSearch(request: MKLocalSearch.Request(completion: suggestion.completion))
        let item: MKMapItem
        do {
            guard let first = try await search.start().mapItems.first else {
                errorMessage = "Couldn't find that place."
                return nil
            }
            item = first
        } catch {
            errorMessage = Self.message(for: error)
            return nil
        }
        let coordinate = item.location.coordinate
        return PlaceResult(
            name: item.name ?? suggestion.title,
            subtitle: suggestion.subtitle,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            timeZoneIdentifier: item.timeZone?.identifier
        )
    }

    func clear() {
        query = ""
        suggestions = []
    }
}

// MapKit calls the completer delegate on the main thread.
extension PlaceSearchModel: @MainActor MKLocalSearchCompleterDelegate {
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        receive(completer.results)
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        fail(error)
    }
}
