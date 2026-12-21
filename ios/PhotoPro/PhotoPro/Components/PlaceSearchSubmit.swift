import SwiftUI

extension View {
    /// The keyboard's Search key picks the first suggestion, as a tap on it does.
    func submitsPlaceSearch(
        _ search: PlaceSearchModel, of triggers: SubmitTriggers, apply: @escaping (PlaceResult) -> Void
    ) -> some View {
        modifier(PlaceSearchSubmit(search: search, triggers: triggers, apply: apply))
    }
}

private struct PlaceSearchSubmit: ViewModifier {
    let search: PlaceSearchModel
    let triggers: SubmitTriggers
    let apply: (PlaceResult) -> Void
    @Environment(LocationStore.self) private var location
    /// Search was pressed before MapKit answered: every keystroke clears the suggestions, so
    /// this is the usual case for a quick typist.
    @State private var waiting = false

    func body(content: Content) -> some View {
        content
            .onSubmit(of: triggers) {
                guard !search.isSearching else { return }
                waiting = search.suggestions.isEmpty
                pickFirst()
            }
            .onChange(of: search.query) { waiting = false }
            .onChange(of: search.suggestions.isEmpty) {
                guard waiting, !search.suggestions.isEmpty else { return }
                waiting = false
                pickFirst()
            }
    }

    private func pickFirst() {
        guard let first = search.suggestions.first else { return }
        search.resolve(first, in: location, apply: apply)
    }
}
