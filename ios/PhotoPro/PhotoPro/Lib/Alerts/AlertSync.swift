import BackgroundTasks
import SwiftUI
import WidgetKit

/// Plans the alerts again and updates the widgets when the place, the forecast or a setting changes,
/// and each time the app opens.
struct AlertSync: ViewModifier {
    let widgetData: WidgetData?
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(WeatherStore.self) private var weather
    @Environment(AlertStore.self) private var alerts
    @Environment(\.scenePhase) private var scenePhase
    /// What the last finished refresh used.
    @State private var applied: Input?
    @State private var hasBeenActive = false

    private struct Input: Equatable {
        let context: AlertStore.Context
        let settings: AlertSettings
        let forecastDate: TimeInterval?
    }

    private struct Trigger: Equatable {
        let input: Input
        let phase: ScenePhase
    }

    /// A forecast borrowed from a nearby spot is not this place's.
    private var ownForecast: WeatherForecast? { weather.borrowedFrom == nil ? weather.forecast : nil }

    private var input: Input {
        Input(
            context: .init(location: location, settings: settings), settings: alerts.settings,
            forecastDate: ownForecast?.fetchedAt
        )
    }

    func body(content: Content) -> some View {
        content
            .task(id: Trigger(input: input, phase: scenePhase)) {
                if scenePhase == .active {
                    hasBeenActive = true
                    // A slider or a moving pin settles first.
                    try? await Task.sleep(for: .seconds(1))
                } else {
                    // A last change made just before leaving the app still counts.
                    guard hasBeenActive, applied != input else { return }
                }
                // Read only now: a place with a saved forecast changes several times in one frame, and
                // SwiftUI leaves out the last of those changes.
                guard !Task.isCancelled else { return }
                let input = input
                // If this refresh is interrupted, even a return to the last completed preset must
                // publish again because the widget may already be showing this one's rules.
                applied = nil
                updateWidgets()
                await alerts.refreshCountdown(input.context, inBackground: scenePhase == .background)
                await alerts.refresh(input.context)
                if !Task.isCancelled { applied = input }
            }
            .onChange(of: scenePhase, initial: true) {
                alerts.readStored()
                if scenePhase == .active, let widgetData {
                    ForecastCache(defaults: .standard).adopt(widgetData.forecast(for: widgetPlace))
                }
                if scenePhase == .background { BackgroundRefresh.schedule(for: alerts) }
            }
    }

    private var widgetPlace: WidgetPlace { WidgetPlace(location: location, settings: settings) }

    private func updateWidgets() {
        widgetData?.update(widgetPlace, forecast: ownForecast)
    }
}

extension WidgetPlace {
    @MainActor
    init(location: LocationStore, settings: SettingsStore) {
        let rules = settings.activePreset.rules
        self.init(
            name: location.displayName, latitude: location.latitude, longitude: location.longitude,
            timeZoneIdentifier: location.timeZoneIdentifier, timeFormat: settings.timeFormat,
            scoringRules: rules == .standard ? nil : rules
        )
    }
}

extension WidgetData {
    /// Has the widgets drawn again when anything they show has changed.
    func update(_ place: WidgetPlace, forecast: WeatherForecast?) {
        if publish(place, forecast: forecast) { WidgetCenter.shared.reloadTimelines(ofKind: Self.widgetKind) }
    }
}

/// Asks iOS to run the app for a moment while it is closed: to follow the forecast for the good light
/// alerts, to plan the alerts further ahead, and to take away a golden hour countdown that is over.
enum BackgroundRefresh {
    /// Also listed in Info.plist.
    static let identifier = "com.cesarcouto.PhotoPro.refresh"

    @MainActor
    static func schedule(for alerts: AlertStore) {
        guard let next = alerts.nextRefresh() else {
            return BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = next
        try? BGTaskScheduler.shared.submit(request)
    }
}
