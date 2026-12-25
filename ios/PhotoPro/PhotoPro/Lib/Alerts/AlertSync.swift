import BackgroundTasks
import Observation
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
            .task(id: scenePhase) { await observeChanges(in: scenePhase) }
            .onChange(of: scenePhase, initial: true) {
                alerts.readStored()
                if scenePhase == .active, let widgetData {
                    ForecastCache(defaults: .standard).adopt(widgetData.forecast(for: widgetPlace))
                }
                if scenePhase == .background { BackgroundRefresh.schedule(for: alerts) }
            }
    }

    /// A place, its cached weather and its time zone can change in one frame. Observe the
    /// stores directly so SwiftUI need not restart a view task for every intermediate value.
    private func observeChanges(in phase: ScenePhase) async {
        if phase == .active { hasBeenActive = true }
        guard hasBeenActive else { return }
        var refresh: Task<Void, Never>?
        defer { refresh?.cancel() }
        var last: Input?
        for await next in Observations({ self.input }) {
            guard !Task.isCancelled else { return }
            guard last != next else { continue }
            // Flush a last edit once on leaving. A later name or zone can still update the
            // widget without cancelling the system's scheduled background refresh.
            if phase == .background, last != nil {
                last = next
                updateWidgets()
                continue
            }
            last = next
            refresh?.cancel()
            // A last change made just before leaving the app still counts.
            guard phase == .active || applied != next else { continue }
            refresh = Task {
                if phase == .active { try? await Task.sleep(for: .seconds(1)) }
                guard !Task.isCancelled else { return }
                let latest = input
                // A cancelled refresh may already have published the widget's new rules.
                applied = nil
                updateWidgets()
                await alerts.refreshCountdown(latest.context, inBackground: phase == .background)
                await alerts.refresh(latest.context, resolvingWith: phase == .background ? location : nil)
                if !Task.isCancelled { applied = latest }
            }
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
            name: location.publicPlaceName, latitude: location.latitude, longitude: location.longitude,
            timeZoneIdentifier: location.coordinateTimeZoneIdentifier, timeFormat: settings.timeFormat,
            scoringRules: rules == .standard ? nil : rules,
            fallbackTimeZoneIdentifier: location.coordinateTimeZoneIdentifier == nil ? location.timeZoneIdentifier : nil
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
