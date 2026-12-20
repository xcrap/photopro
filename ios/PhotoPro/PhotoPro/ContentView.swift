import SwiftUI

struct ContentView: View {
    @State private var compact = false
    @State private var opportunities = OpportunityStore()
    @Environment(LocationStore.self) private var location
    @State private var plan = PlanningStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let query = OpportunityQuery(location: location, plan: plan)
        // A year scanned in the device's zone would be wrong and cached: wait for the location's.
        let scan: OpportunityQuery? = location.isResolvingTimeZone ? nil : query
        TabView {
            Tab("Home", systemImage: "house.fill") {
                NavigationStack { HomePage() }
            }
            Tab("Week", systemImage: "cloud.sun.fill") {
                NavigationStack { WeatherPage() }
            }
            Tab("Sun", systemImage: "sun.max.fill") {
                NavigationStack { SunPage() }
            }
            Tab("Moon", systemImage: "moon.fill") {
                NavigationStack { MoonPage() }
            }
            Tab("Night", systemImage: "star.fill") {
                NavigationStack { NightPage() }
            }
        }
        .tint(Theme.primary)
        .environment(\.compactPhone, compact)
        .onGeometryChange(for: Bool.self) { geometry in
            geometry.size.width < 389 && geometry.size.height < 720
        } action: { compact = $0 }
        .environment(plan)
        .environment(opportunities)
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
}

#Preview {
    ContentView()
        .environment(LocationStore())
        .environment(SettingsStore())
        .environment(WeatherStore())
        .environment(HorizonStore())
        .preferredColorScheme(.dark)
}
