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
        didSet {
            if oldValue != query { updateQuery() }
        }
    }
    private(set) var suggestions: [Suggestion] = []
    private var selectionID: UUID?
    @ObservationIgnored private var request: MKLocalSearch?
    var isSearching: Bool { selectionID != nil }
    private(set) var errorMessage: String?
    /// MapKit answered the current text with no places.
    private(set) var foundNothing = false

    private static let noMatches = "No places found. Check the spelling or try a nearby town."

    var feedback: String? {
        errorMessage ?? (foundNothing ? Self.noMatches : nil)
    }

    /// Prefer places in this region, such as the visible map.
    @ObservationIgnored var region: MKCoordinateRegion? {
        didSet {
            if let region { completer?.region = region }
        }
    }

    /// Created by the first query, so a screen that never searches allocates no completer.
    @ObservationIgnored private var completer: MKLocalSearchCompleter?

    private func updateQuery() {
        cancelSelection()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, completer?.queryFragment == trimmed { return }
        suggestions = []
        errorMessage = nil
        foundNothing = false
        if trimmed.isEmpty {
            completer?.delegate = nil
            completer?.cancel()
            completer = nil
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

    func receive(_ results: [MKLocalSearchCompletion]) {
        errorMessage = nil
        suggestions = results.prefix(8).enumerated().map { index, completion in
            Suggestion(id: index, title: completion.title, subtitle: completion.subtitle, completion: completion)
        }
        foundNothing = results.isEmpty
    }

    /// Drop the previous text's suggestions, so they never sit beside an error.
    func fail(_ error: Error) {
        suggestions = []
        errorMessage = nil
        foundNothing = false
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
        case .placemarkNotFound, .directionsNotFound:
            noMatches
        default:
            "Search isn't available. Check your connection and try again."
        }
    }

    /// Reserve the selection synchronously with the tap. A cancelled MapKit callback may still
    /// arrive, so accept only the active request and only if the user has not moved on.
    func beginSelection(in location: LocationStore, apply: @escaping (PlaceResult) -> Void)
        -> @MainActor (Result<PlaceResult, Error>) -> Void {
        cancelSelection()
        errorMessage = nil
        let id = UUID()
        selectionID = id
        let revision = location.selectionRevision
        return { [weak self] result in
            guard let self, self.selectionID == id else { return }
            self.selectionID = nil
            self.request = nil
            guard revision == location.selectionRevision else { return }
            switch result {
            case .success(let place): apply(place)
            case .failure(let error): self.errorMessage = Self.message(for: error)
            }
        }
    }

    func resolve(_ suggestion: Suggestion, in location: LocationStore, apply: @escaping (PlaceResult) -> Void) {
        let finish = beginSelection(in: location, apply: apply)
        let search = MKLocalSearch(request: MKLocalSearch.Request(completion: suggestion.completion))
        request = search
        search.start { response, error in
            guard let item = response?.mapItems.first else {
                finish(.failure(error ?? MKError(.placemarkNotFound)))
                return
            }
            let coordinate = item.location.coordinate
            finish(.success(PlaceResult(
                name: item.name ?? suggestion.title,
                subtitle: suggestion.subtitle,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                timeZoneIdentifier: item.timeZone?.identifier
            )))
        }
    }

    func cancelSelection() {
        selectionID = nil
        request?.cancel()
        request = nil
    }

    func clear() {
        cancelSelection()
        query = ""
    }
}

// MapKit calls the completer delegate on the main thread.
extension PlaceSearchModel: @MainActor MKLocalSearchCompleterDelegate {
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        guard completer === self.completer else { return }
        receive(completer.results)
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        guard completer === self.completer else { return }
        fail(error)
    }
}
