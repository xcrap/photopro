import SwiftUI

/// A value route keeps the destination alive when moving the pin changes the
/// event list or the forecast that first opened the map.
struct ShotMap: Hashable {
    let time: Date
    let body: MapPlannerPage.Bodies
}

/// The toolbar's map on the shared day. A value route builds the page only when it opens,
/// not on every clock tick of the tab underneath.
struct PlannerMap: Hashable {
    let body: MapPlannerPage.Bodies
}

extension View {
    func mapDestinations() -> some View {
        navigationDestination(for: ShotMap.self) { target in
            MapPlannerPage(initialBody: target.body, eventTime: target.time)
        }
        .navigationDestination(for: PlannerMap.self) { target in
            MapPlannerPage(initialBody: target.body)
        }
    }
}
