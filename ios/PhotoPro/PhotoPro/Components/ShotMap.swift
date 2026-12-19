import SwiftUI

/// A value route keeps the destination alive when moving the pin changes the
/// event list or the forecast that first opened the map.
struct ShotMap: Hashable {
    let time: Date
    let body: MapPlannerPage.Bodies
}

extension View {
    func mapDestinations() -> some View {
        navigationDestination(for: ShotMap.self) { target in
            MapPlannerPage(initialBody: target.body, eventTime: target.time)
        }
    }
}
