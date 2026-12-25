import Network
import SwiftUI
import UserNotifications

@main
struct PhotoProApp: App {
    /// Unit tests run inside the app (TEST_HOST). As their host it shows nothing, never asks for the
    /// location and fetches nothing. UI tests launch the app as a normal process, so they see the app.
    static let hostsUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    @State private var locationStore: LocationStore
    @State private var settingsStore: SettingsStore
    @State private var weatherStore: WeatherStore
    @State private var horizonStore: HorizonStore
    @State private var alertStore: AlertStore
    @State private var alertRouter: AlertRouter
    /// Where the widgets read the current place. The UI tests leave the widgets alone.
    private let widgetData: WidgetData?

    init() {
        // Before the app finishes launching, to receive the tap on an alert that started it.
        let router = AlertRouter()
        UNUserNotificationCenter.current().delegate = router
        _alertRouter = State(initialValue: router)
        #if DEBUG
        if UITestLaunch.isActive {
            let location = UITestLaunch.locationStore()
            _locationStore = State(initialValue: location)
            _settingsStore = State(initialValue: UITestLaunch.settingsStore())
            _weatherStore = State(initialValue: UITestLaunch.weatherStore(for: location))
            _horizonStore = State(initialValue: UITestLaunch.horizonStore())
            _alertStore = State(initialValue: UITestLaunch.alertStore())
            widgetData = nil
            UITestLaunch.openAlert(with: router)
            return
        }
        #endif
        // Before the other stores: it tells a new install by the data they have not stored yet.
        _settingsStore = State(initialValue: SettingsStore())
        _horizonStore = State(initialValue: HorizonStore())
        _alertStore = State(initialValue: AlertStore())
        widgetData = .shared
        let location = Self.hostsUnitTests
            ? LocationStore(usesGPS: false, reverseGeocode: { _, _ in nil })
            : LocationStore()
        _locationStore = State(initialValue: location)
        // Only the current location's cached forecast is loaded at startup.
        _weatherStore = State(initialValue: WeatherStore(latitude: location.latitude, longitude: location.longitude, timeZone: location.timeZoneIdentifier.flatMap(TimeZone.init(identifier:))))
    }

    var body: some Scene {
        WindowGroup {
            if Self.hostsUnitTests {
                Color.clear
            } else {
                ContentView()
                    .modifier(WeatherSync())
                    .modifier(AlertSync(widgetData: widgetData))
                    .environment(locationStore)
                    .environment(settingsStore)
                    .environment(weatherStore)
                    .environment(horizonStore)
                    .environment(alertStore)
                    .environment(alertRouter)
                    .preferredColorScheme(.dark)
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) { await refreshInBackground() }
    }

    /// iOS decides when this runs. It ends old countdowns, loads the forecasts and plans the alerts again.
    private func refreshInBackground() async {
        // Still locked, the places would be New York and the alerts off: those already waiting stay.
        guard settingsStore.readStored(), locationStore.readStored(), alertStore.readStored() else {
            return BackgroundRefresh.schedule(for: alertStore)
        }
        // Read after each suspension. The app can open and a different preset can be selected
        // while iOS is checking permissions or removing a countdown.
        var context: AlertStore.Context { .init(location: locationStore, settings: settingsStore) }
        // The widgets and the alerts go by the same forecast, whichever of them loaded it.
        let place = WidgetPlace(location: locationStore, settings: settingsStore)
        let forecasts = ForecastCache(defaults: .standard)
        forecasts.adopt(widgetData?.forecast(for: place))
        await alertStore.checkPermission()
        await alertStore.refreshCountdown(context, inBackground: true)
        BackgroundRefresh.schedule(for: alertStore)
        await alertStore.refresh(context, inBackground: true, resolvingWith: locationStore)
        // A foreground edit while the background request was running takes precedence.
        let current = WidgetPlace(location: locationStore, settings: settingsStore)
        widgetData?.update(current, forecast: forecasts.all()[current.key])
    }
}

/// Only wake while active. Refresh immediately on return, when the cache expires, when the connection
/// comes back or when the location changes. A zone resolved after the forecast arrives also regroups its hours.
private struct WeatherSync: ViewModifier {
    @Environment(LocationStore.self) private var locationStore
    @Environment(SettingsStore.self) private var settingsStore
    @Environment(WeatherStore.self) private var weatherStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var reconnections = 0

    private struct Context: Equatable {
        let key: String
        let zone: TimeZone?
        let active: Bool
    }

    private struct RefreshSchedule: Equatable {
        let context: Context
        let lastUpdated: Date?
    }

    private var zone: TimeZone? { locationStore.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) }

    private var forecastSignature: String? {
        // A forecast borrowed from a nearby spot has no say in this one's time zone.
        guard let forecast = weatherStore.forecast, weatherStore.borrowedFrom == nil else { return nil }
        return "\(forecast.cacheKey)|\(forecast.timezone)"
    }

    func body(content: Content) -> some View {
        let context = Context(key: locationStore.coordinateKey, zone: zone, active: scenePhase == .active)
        content
            .onChange(of: settingsStore.activePreset.rules, initial: true) {
                weatherStore.useRules(settingsStore.activePreset.rules)
            }
            .onChange(of: context, initial: true) {
                // Before the first frame, in case they were still locked when iOS started the app.
                settingsStore.readStored()
                locationStore.readStored()
                weatherStore.prepare(latitude: locationStore.latitude, longitude: locationStore.longitude, timeZone: zone)
            }
            // A successful retry or pull to refresh can introduce an earlier deadline
            // (for example, dusk before the offline retry timer would have fired).
            .task(id: RefreshSchedule(context: context, lastUpdated: weatherStore.lastUpdated)) {
                guard context.active else { return }
                while !Task.isCancelled {
                    await weatherStore.fetchForecast(
                        latitude: locationStore.latitude, longitude: locationStore.longitude, timeZone: context.zone
                    )
                    let delay = weatherStore.nextCheck(after: Date())
                    try? await Task.sleep(for: .seconds(delay))
                }
            }
            .task(id: context.active) {
                guard context.active else {
                    reconnections = 0
                    return
                }
                locationStore.retryPlaceLookup()
                var connection = ConnectionReturn()
                for await path in NWPathMonitor() {
                    if connection.isBack(online: path.status == .satisfied) { reconnections += 1 }
                }
            }
            .task(id: reconnections) {
                // Another return restarts the wait, so a flapping link makes one request.
                guard reconnections > 0 else { return }
                try? await Task.sleep(for: .seconds(weatherStore.reconnectDelay(after: Date())))
                guard !Task.isCancelled, scenePhase == .active else { return }
                locationStore.retryPlaceLookup()
                // The location may have changed during the wait, so `context` can be out of date.
                await weatherStore.fetchForecast(
                    latitude: locationStore.latitude, longitude: locationStore.longitude, timeZone: zone
                )
            }
            .onChange(of: forecastSignature, initial: true) {
                guard forecastSignature != nil, let forecast = weatherStore.forecast, !forecast.timezone.isEmpty else { return }
                locationStore.applyForecastTimeZone(
                    forecast.timezone, latitude: forecast.latitude, longitude: forecast.longitude
                )
            }
    }
}
