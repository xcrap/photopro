import SwiftUI

struct ContentView: View {
    private enum Page {
        case home, week, sun, moon, night
    }

    @State private var compact = false
    @State private var page = Page.home
    @State private var homePath = NavigationPath()
    /// A new number builds the tabs, or the stack of one, again: that closes what is open in them.
    @State private var tabsID = 0
    @State private var homeID = 0
    @State private var nightID = 0
    @State private var nightSection = NightPage.Section.tonight
    @State private var opportunities = OpportunityStore()
    @Environment(LocationStore.self) private var location
    @Environment(AlertRouter.self) private var alertRouter
    @State private var plan = PlanningStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let query = OpportunityQuery(location: location, plan: plan)
        // A year scanned in the device's zone would be wrong and cached: wait for the location's.
        let scan: OpportunityQuery? = location.isResolvingTimeZone ? nil : query
        TabView(selection: $page) {
            Tab("Home", systemImage: "house.fill", value: .home) {
                NavigationStack(path: $homePath) { HomePage() }.id(homeID)
            }
            Tab("Week", systemImage: "cloud.sun.fill", value: .week) {
                NavigationStack { WeatherPage() }
            }
            Tab("Sun", systemImage: "sun.max.fill", value: .sun) {
                NavigationStack { SunPage() }
            }
            Tab("Moon", systemImage: "moon.fill", value: .moon) {
                NavigationStack { MoonPage() }
            }
            Tab("Night", systemImage: "star.fill", value: .night) {
                NavigationStack { NightPage(section: $nightSection) }.id(nightID)
            }
        }
        .id(tabsID)
        .tint(Theme.primary)
        .environment(\.compactPhone, compact)
        .onGeometryChange(for: Bool.self) { geometry in
            geometry.size.width < 389 && geometry.size.height < 720
        } action: { compact = $0 }
        .environment(plan)
        .environment(opportunities)
        .onChange(of: alertRouter.target, initial: true) { openAlert() }
        .task(id: scan) {
            guard let scan else { return }
            await opportunities.load(scan, latitude: location.latitude, longitude: location.longitude)
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            location.refreshIfStale()
            while !Task.isCancelled {
                plan.refresh()
                try? await Task.sleep(for: .seconds(PlanningStore.nextTick(after: Date(), in: location.timeZone)))
            }
        }
    }

    /// Follow a tapped alert to its place and moment.
    private func openAlert() {
        guard let target = alertRouter.take() else { return }
        if let place = target.destination(
            saved: location.savedLocations, latitude: location.latitude, longitude: location.longitude, followsGPS: location.gpsEnabled
        ) {
            location.useSavedLocation(place)
        }
        if isCovered { tabsID += 1 }
        switch target.page {
        case .sun, .moon:
            // Two alerts of one event open the same map, where the time or the pin may have moved since.
            homeID += 1
            page = .home
            homePath = NavigationPath([ShotMap(time: target.time, body: target.page == .sun ? .sun : .moon)])
        case .night:
            plan.showNight(of: target, in: location.timeZone)
            nightSection = .meteors
            nightID += 1
            page = .night
        }
    }

    /// A sheet or a dialog is open. It would stay over the page of the alert.
    private var isCovered: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .contains { $0.rootViewController?.presentedViewController != nil }
    }
}

#Preview {
    ContentView()
        .environment(LocationStore())
        .environment(SettingsStore())
        .environment(WeatherStore())
        .environment(HorizonStore())
        .environment(AlertStore())
        .environment(AlertRouter())
        .preferredColorScheme(.dark)
}
