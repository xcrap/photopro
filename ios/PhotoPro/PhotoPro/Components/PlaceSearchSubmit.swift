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

    func body(content: Content) -> some View {
        content.onSubmit(of: triggers) { search.submit(in: location, apply: apply) }
    }
}
