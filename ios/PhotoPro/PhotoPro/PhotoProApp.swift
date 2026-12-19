import SwiftUI

@main
struct PhotoProApp: App {
    @State private var locationStore: LocationStore
    @State private var settingsStore = SettingsStore()
    @State private var weatherStore: WeatherStore
    @State private var horizonStore = HorizonStore()

    init() {
        let location = LocationStore()
        _locationStore = State(initialValue: location)
        // Only the current location's cached forecast is loaded at startup.
        _weatherStore = State(initialValue: WeatherStore(latitude: location.latitude, longitude: location.longitude, timeZone: location.timeZoneIdentifier.flatMap(TimeZone.init(identifier:))))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .modifier(WeatherSync())
                .environment(locationStore)
                .environment(settingsStore)
                .environment(weatherStore)
                .environment(horizonStore)
                .preferredColorScheme(.dark)
        }
    }
}

/// Only wake while active. Refresh immediately on return, when the cache expires or when
/// the location changes. A zone resolved after the forecast arrives also regroups its hours.
private struct WeatherSync: ViewModifier {
    @Environment(LocationStore.self) private var locationStore
    @Environment(WeatherStore.self) private var weatherStore
    @Environment(\.scenePhase) private var scenePhase

    private struct Context: Equatable {
        let key: String
        let zone: TimeZone?
        let active: Bool
    }

    private var forecastSignature: String? {
        guard let forecast = weatherStore.forecast else { return nil }
        return "\(forecast.cacheKey)|\(forecast.timezone)"
    }

    func body(content: Content) -> some View {
        let context = Context(
            key: locationStore.coordinateKey,
            zone: locationStore.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)),
            active: scenePhase == .active
        )
        content
            .onChange(of: context, initial: true) {
                weatherStore.prepare(
                    latitude: locationStore.latitude, longitude: locationStore.longitude, timeZone: context.zone
                )
            }
            .task(id: context) {
                guard context.active else { return }
                while !Task.isCancelled {
                    await weatherStore.fetchForecast(
                        latitude: locationStore.latitude, longitude: locationStore.longitude, timeZone: context.zone
                    )
                    let delay = weatherStore.nextCheck(after: Date(), timeZone: locationStore.timeZone)
                    try? await Task.sleep(for: .seconds(delay))
                }
            }
            .onChange(of: forecastSignature, initial: true) {
                guard let forecast = weatherStore.forecast, !forecast.timezone.isEmpty else { return }
                locationStore.applyForecastTimeZone(
                    forecast.timezone, latitude: forecast.latitude, longitude: forecast.longitude
                )
            }
    }
}
