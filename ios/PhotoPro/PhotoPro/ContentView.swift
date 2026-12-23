import SwiftUI

struct ContentView: View {
    private enum Page {
        case home, week, sun, moon, night
    }

    @State private var compact = false
    @State private var page = Page.home
    @State private var homePath = NavigationPath()
    @State private var nightSection = NightPage.Section.milkyWay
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
                NavigationStack(path: $homePath) { HomePage() }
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
                NavigationStack { NightPage(section: $nightSection) }
            }
        }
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
        if let saved = location.savedLocations.first(where: { $0.id == target.savedPlaceID }),
           LocationKey.make(latitude: saved.latitude, longitude: saved.longitude) != location.coordinateKey {
            location.useSavedLocation(saved)
        }
        switch target.page {
        case .sun, .moon:
            page = .home
            homePath = NavigationPath([ShotMap(time: target.time, body: target.page == .sun ? .sun : .moon)])
        case .night:
            nightSection = .meteors
            page = .night
        }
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
