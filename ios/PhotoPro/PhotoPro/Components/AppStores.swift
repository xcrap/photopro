import SwiftUI

/// Every store, for the pages a screen opens. When a page is pushed while the tab is still changing,
/// SwiftUI can evaluate it before it has the environment of its stack, and a missing store ends the
/// app. A page that gets its stores from the screen that opens it always has them.
struct AppStores: DynamicProperty {
    @Environment(LocationStore.self) fileprivate var location
    @Environment(SettingsStore.self) fileprivate var settings
    @Environment(WeatherStore.self) fileprivate var weather
    @Environment(HorizonStore.self) fileprivate var horizon
    @Environment(AlertStore.self) fileprivate var alerts
    @Environment(PlanningStore.self) fileprivate var plan
    @Environment(OpportunityStore.self) fileprivate var opportunities
}

extension View {
    func environment(_ stores: AppStores) -> some View {
        environment(stores.location)
            .environment(stores.settings)
            .environment(stores.weather)
            .environment(stores.horizon)
            .environment(stores.alerts)
            .environment(stores.plan)
            .environment(stores.opportunities)
    }
}
